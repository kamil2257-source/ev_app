import Foundation

// Stream JPEG bytes rather than base64-encoding all photographs in memory.
// Older version-1 JSON backups remain readable.
enum BackupArchive {
    private static let magic = Data("EVBACKUP2\n".utf8)
    private struct Manifest: Codable {
        var version = 2
        var records: [Record]
        var photos: [String]
    }
    struct Imported {
        var records: [Record]
        var newPhotos: [String]
    }
    static func write(records: [Record], directory: URL) throws -> URL {
        let included = records
        let names = Array(Set(included.flatMap(\.managedFiles))).sorted()
        let manifest = try JSONEncoder().encode(Manifest(records: included, photos: names))
        let destination = FileManager.default.temporaryDirectory.appendingPathComponent("EV-app-\(UUID().uuidString.prefix(8)).evbackup")
        try Data().write(to: destination, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        let output = try FileHandle(forWritingTo: destination)
        do {
            defer { try? output.close() }
            try output.write(contentsOf: magic)
            try writeSize(UInt64(manifest.count), to: output)
            try output.write(contentsOf: manifest)
            for name in names {
                guard safeName(name) else { throw CocoaError(.fileReadCorruptFile) }
                let source = directory.appendingPathComponent(name)
                let size = try FileManager.default.attributesOfItem(atPath: source.path)[.size] as? NSNumber
                guard let size else { throw CocoaError(.fileReadCorruptFile) }
                try writeSize(size.uint64Value, to: output)
                let input = try FileHandle(forReadingFrom: source)
                do { try copy(input, to: output, bytes: size.uint64Value); try input.close() }
                catch { try? input.close(); throw error }
            }
            return destination
        } catch {
            try? output.close(); try? FileManager.default.removeItem(at: destination); throw error
        }
    }
    static func read(url: URL, directory: URL) throws -> Imported {
        let input = try FileHandle(forReadingFrom: url); defer { try? input.close() }
        let prefix = try input.read(upToCount: magic.count) ?? Data()
        if prefix != magic { return try readLegacy(url: url, directory: directory) }
        let manifestSize = try readSize(from: input)
        // Metadata guard only; photo files are streamed and have no count/size cap.
        guard manifestSize <= 64 * 1024 * 1024 else { throw CocoaError(.fileReadCorruptFile) }
        let manifest = try JSONDecoder().decode(Manifest.self, from: readExact(Int(manifestSize), from: input))
        guard manifest.version == 2, Set(manifest.records.map(\.id)).count == manifest.records.count,
              Set(manifest.photos).count == manifest.photos.count, manifest.photos.allSatisfy(safeName) else { throw CocoaError(.fileReadCorruptFile) }
        var mapping: [String: String] = [:]
        var created: [String] = []
        do {
            for oldName in manifest.photos {
                let size = try readSize(from: input)
                let newName = UUID().uuidString + (oldName.hasSuffix(".evfile") ? ".evfile" : ".jpg")
                let target = directory.appendingPathComponent(newName)
                try Data().write(to: target, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
                created.append(newName)
                let output = try FileHandle(forWritingTo: target)
                do { try copy(input, to: output, bytes: size); try output.close() }
                catch { try? output.close(); throw error }
                mapping[oldName] = newName
            }
            guard (try input.read(upToCount: 1) ?? Data()).isEmpty else { throw CocoaError(.fileReadCorruptFile) }
            var records = manifest.records
            for i in records.indices {
                records[i].photoIDs = try records[i].photoIDs.map { name in
                    guard let replacement = mapping[name] else { throw CocoaError(.fileReadCorruptFile) }; return replacement
                }
                if !records[i].attachments.isEmpty {
                    records[i].attachments = try records[i].attachments.map { item in
                        guard let replacement = mapping[item.storageName] else { throw CocoaError(.fileReadCorruptFile) }
                        return EVAttachment(storageName: replacement, name: item.name)
                    }
                }
            }
            return Imported(records: records, newPhotos: created)
        } catch {
            for name in created { try? FileManager.default.removeItem(at: directory.appendingPathComponent(name)) }; throw error
        }
    }
    private static func readLegacy(url: URL, directory: URL) throws -> Imported {
        let backup = try JSONDecoder().decode(Backup.self, from: Data(contentsOf: url, options: .mappedIfSafe))
        guard backup.version == 1, Set(backup.records.map(\.id)).count == backup.records.count,
              Set(backup.photos.map(\.name)).count == backup.photos.count else { throw CocoaError(.fileReadCorruptFile) }
        var mapping: [String: String] = [:]
        var created: [String] = []
        do {
            for photo in backup.photos {
                guard safeName(photo.name) else { throw CocoaError(.fileReadCorruptFile) }
                let newName = UUID().uuidString + ".jpg"
                try photo.data.write(to: directory.appendingPathComponent(newName), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
                created.append(newName); mapping[photo.name] = newName
            }
            var records = backup.records
            for i in records.indices {
                records[i].photoIDs = try records[i].photoIDs.map { name in
                    guard let replacement = mapping[name] else { throw CocoaError(.fileReadCorruptFile) }; return replacement
                }
            }
            return Imported(records: records, newPhotos: created)
        } catch {
            for name in created { try? FileManager.default.removeItem(at: directory.appendingPathComponent(name)) }; throw error
        }
    }
    private static func safeName(_ name: String) -> Bool {
        !name.isEmpty && !name.contains("/") && !name.contains("\\") && !name.contains("..") && (name.hasSuffix(".jpg") || EVAttachment.isSafe(name))
    }
    private static func writeSize(_ size: UInt64, to file: FileHandle) throws {
        var size = size.bigEndian
        try withUnsafeBytes(of: &size) { try file.write(contentsOf: Data($0)) }
    }
    private static func readSize(from file: FileHandle) throws -> UInt64 {
        try readExact(8, from: file).reduce(UInt64(0)) { ($0 << 8) | UInt64($1) }
    }
    private static func readExact(_ count: Int, from file: FileHandle) throws -> Data {
        var data = Data()
        while data.count < count {
            guard let part = try file.read(upToCount: min(1024 * 1024, count - data.count)), !part.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
            data.append(part)
        }
        return data
    }
    private static func copy(_ input: FileHandle, to output: FileHandle, bytes: UInt64) throws {
        var remaining = bytes
        while remaining > 0 {
            let part = try readExact(Int(min(remaining, 1024 * 1024)), from: input)
            try output.write(contentsOf: part); remaining -= UInt64(part.count)
        }
    }
}
