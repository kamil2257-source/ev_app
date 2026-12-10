import Foundation
import Combine
import CryptoKit
import UniformTypeIdentifiers

extension Notification.Name {
    static let evVaultDidLock = Notification.Name("EVVaultDidLock")
}

enum VaultItemKind: String, Codable, CaseIterable {
    case photo, video, document, audio, note, card

    var title: String {
        switch self {
        case .photo: return "Zdjęcie"
        case .video: return "Film"
        case .document: return "Dokument"
        case .audio: return "Nagranie"
        case .note: return "Notatka"
        case .card: return "Karta płatnicza"
        }
    }
    var symbol: String {
        switch self {
        case .photo: return "photo"
        case .video: return "film"
        case .document: return "doc"
        case .audio: return "waveform"
        case .note: return "note.text"
        case .card: return "creditcard"
        }
    }
    static func classify(_ name: String) -> Self {
        let type = UTType(filenameExtension: (name as NSString).pathExtension)
        if type?.conforms(to: .image) == true { return .photo }
        if type?.conforms(to: .movie) == true { return .video }
        if type?.conforms(to: .audio) == true { return .audio }
        return .document
    }
}

struct VaultItemInfo: Codable, Identifiable {
    var version = 1
    let id: String
    let vaultID: String
    var kind: VaultItemKind
    var title = ""
    var body = ""
    var holder = ""
    var number = ""
    var expiry = ""
    var name = ""
    var bytes = 0
    var sha256 = ""

    init(id: UUID, vaultID: UUID, kind: VaultItemKind) {
        self.id = id.uuidString.lowercased()
        self.vaultID = vaultID.uuidString.lowercased()
        self.kind = kind
    }

    func matches(record: Record, vaultID: UUID) -> Bool {
        version == 1 && self.vaultID == vaultID.uuidString.lowercased() &&
        id == record.vaultItemDataID && bytes >= 0 &&
        (kind == .card || kind == .note ? record.attachments.isEmpty : sha256.count == 64)
    }
}

enum VaultItemIssue: LocalizedError {
    case locked, corrupted, save, changed, unavailable
    var errorDescription: String? {
        switch self {
        case .locked: return "Sejf został zamknięty."
        case .corrupted: return "Nie można potwierdzić integralności pliku sejfu."
        case .save: return "Nie udało się zapisać elementu w sejfie."
        case .changed: return "Plik źródłowy zmienił się. Oryginał pozostawiono."
        case .unavailable: return "Nie można odczytać wybranego pliku."
        }
    }
}

/// Every plaintext staging/preview file belongs to one unlock. Clearing this
/// directory also unlinks files still opened by a cancelled producer.
final class VaultFileSession: ObservableObject, @unchecked Sendable {
    private let lock = NSLock()
    private var closed = false
    private let directory: URL
    private var lockObserver: NSObjectProtocol?
    private static let base: URL = {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("KamLynx-private-vault", isDirectory: true)
        // Remove private preview files left behind by an interrupted process.
        try? FileManager.default.removeItem(at: root)
        return root
    }()

    static func purgeInterruptedFiles() { _ = base }

    init() {
        directory = Self.base.appendingPathComponent(UUID().uuidString, isDirectory: true)
        lockObserver = NotificationCenter.default.addObserver(forName: .evVaultDidLock, object: nil, queue: nil) { [weak self] _ in self?.close() }
    }

    func whileOpen<T>(_ block: () throws -> T) throws -> T {
        lock.lock(); defer { lock.unlock() }
        guard !closed, !Task.isCancelled else { throw VaultItemIssue.locked }
        return try block()
    }

    func check() throws { try whileOpen {} }

    func temporaryFile(ext: String) throws -> URL {
        try whileOpen {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                attributes: [.protectionKey: FileProtectionType.complete, .posixPermissions: 0o700])
            let safe = ext.count <= 12 && ext.utf8.allSatisfy { (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) }
            let url = directory.appendingPathComponent(UUID().uuidString)
            return safe && !ext.isEmpty ? url.appendingPathExtension(ext) : url
        }
    }

    func close() {
        lock.lock(); closed = true
        try? FileManager.default.removeItem(at: directory)
        lock.unlock()
    }
    deinit {
        if let lockObserver { NotificationCenter.default.removeObserver(lockObserver) }
        close()
    }
}

struct VaultPreparedItem {
    var info: VaultItemInfo
    var chunks: [URL]
    func discard() { for url in chunks { try? FileManager.default.removeItem(at: url) } }
}

enum VaultItemFiles {
    static let chunkBytes = 1_048_576

    private static func aad(_ info: VaultItemInfo, _ index: Int) -> Data {
        Data("KamLynx-vault-file-v1:\(info.vaultID):\(info.id):\(index)".utf8)
    }

    private static func hex(_ hash: SHA256.Digest) -> String { hash.map { String(format: "%02x", $0) }.joined() }

    static func stage(_ source: URL, name: String, vaultID: UUID, key: SymmetricKey, session: VaultFileSession) throws -> VaultPreparedItem {
        try session.check()
        let properties = try source.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard properties.isRegularFile == true, properties.isSymbolicLink != true else { throw VaultItemIssue.unavailable }
        let filename = URL(fileURLWithPath: name).lastPathComponent
        var result = VaultPreparedItem(info: VaultItemInfo(id: UUID(), vaultID: vaultID, kind: .classify(filename)), chunks: [])
        result.info.title = filename.isEmpty ? "Plik" : filename
        result.info.name = result.info.title
        let input = try FileHandle(forReadingFrom: source)
        defer { try? input.close() }
        do {
            var hash = SHA256()
            while true {
                try session.check()
                var bytes = Data()
                // Short reads are legal (for example from a File Provider).
                while bytes.count < chunkBytes, let part = try input.read(upToCount: chunkBytes - bytes.count), !part.isEmpty { bytes.append(part) }
                if bytes.isEmpty { break }
                hash.update(data: bytes)
                result.info.bytes += bytes.count
                let encrypted = try AES.GCM.seal(bytes, using: key, authenticating: aad(result.info, result.chunks.count))
                guard let data = encrypted.combined else { throw VaultItemIssue.save }
                let url = try session.temporaryFile(ext: "evfile")
                try data.write(to: url, options: [.atomic, .completeFileProtection])
                result.chunks.append(url)
            }
            result.info.sha256 = hex(hash.finalize())
            try verify(result.info, chunks: result.chunks, key: key, session: session)
            return result
        } catch { result.discard(); throw error }
    }

    /// Check the authenticated manifest against every committed byte before
    /// deleting an original or exposing a plaintext preview.
    static func verify(_ info: VaultItemInfo, chunks: [URL], key: SymmetricKey, session: VaultFileSession, output: FileHandle? = nil) throws {
        guard info.bytes >= 0, chunks.count == info.bytes / chunkBytes + (info.bytes % chunkBytes == 0 ? 0 : 1) else { throw VaultItemIssue.corrupted }
        var hash = SHA256(), remaining = info.bytes
        for (index, url) in chunks.enumerated() {
            try session.check()
            let expected = min(chunkBytes, remaining)
            guard (try url.resourceValues(forKeys: [.fileSizeKey])).fileSize == expected + 28 else { throw VaultItemIssue.corrupted }
            let cipher = try Data(contentsOf: url)
            let clear = try AES.GCM.open(AES.GCM.SealedBox(combined: cipher), using: key, authenticating: aad(info, index))
            guard clear.count == expected else { throw VaultItemIssue.corrupted }
            remaining -= clear.count; hash.update(data: clear)
            try output?.write(contentsOf: clear)
        }
        try session.check()
        guard remaining == 0, hex(hash.finalize()) == info.sha256 else { throw VaultItemIssue.corrupted }
    }

    static func preview(_ info: VaultItemInfo, chunks: [URL], key: SymmetricKey, session: VaultFileSession) throws -> URL {
        let url = try session.temporaryFile(ext: (info.name as NSString).pathExtension)
        try Data().write(to: url, options: [.completeFileProtection])
        do {
            let output = try FileHandle(forWritingTo: url)
            defer { try? output.close() }
            try verify(info, chunks: chunks, key: key, session: session, output: output)
            return url
        } catch { try? FileManager.default.removeItem(at: url); throw error }
    }

    static func removeImportedFile(_ source: URL, info: VaultItemInfo, storeDirectory: URL, session: VaultFileSession) throws {
        let sourcePath = source.standardizedFileURL.resolvingSymlinksInPath().path
        let ownPath = storeDirectory.standardizedFileURL.resolvingSymlinksInPath().path
        guard !sourcePath.hasPrefix(ownPath + "/"), sourcePath != ownPath else { throw VaultItemIssue.changed }
        var coordinationError: NSError?, removalError: Error?
        NSFileCoordinator().coordinate(writingItemAt: source, options: .forDeleting, error: &coordinationError) { url in
            do {
                let values = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey])
                guard values.isRegularFile == true, values.isSymbolicLink != true, values.fileSize == info.bytes else { throw VaultItemIssue.changed }
                let input = try FileHandle(forReadingFrom: url); defer { try? input.close() }
                var hash = SHA256()
                while let part = try input.read(upToCount: chunkBytes), !part.isEmpty { try session.check(); hash.update(data: part) }
                guard hex(hash.finalize()) == info.sha256 else { throw VaultItemIssue.changed }
                try session.whileOpen { try FileManager.default.removeItem(at: url) }
            } catch { removalError = error }
        }
        if let error = coordinationError { throw error }
        if let error = removalError { throw error }
    }
}
