import SwiftUI
import CryptoKit
import PhotosUI
import UniformTypeIdentifiers

private enum VaultItemsPanel: String, Identifiable {
    case photo, movie, voice, photos, browser, editor, details
    var id: String { rawValue }
}

@MainActor
struct VaultItemsSection: View {
    @EnvironmentObject private var store: Store
    @Environment(\.scenePhase) private var phase
    let vaultID: UUID
    let key: SymmetricKey
    @Binding var browserURL: URL?
    @State private var initialURL: URL?
    init(vaultID: UUID, key: SymmetricKey, browserURL: Binding<URL?> = .constant(nil)) {
        self.vaultID = vaultID; self.key = key; _browserURL = browserURL
    }
    @StateObject private var files = VaultFileSession()
    @State private var panel: VaultItemsPanel?
    @State private var filePicker = false
    @State private var moving = true
    @State private var busy = false
    @State private var message: String?
    @State private var draft: VaultItemInfo?
    @State private var selected: Record?

    private var records: [Record] {
        store.records.filter { $0.workspace == .home && $0.evFields["entity"]?.stringValue == "passwordVaultItem" }
            .sorted { $0.created > $1.created }
    }
    private func info(_ record: Record) -> VaultItemInfo? {
        guard let raw = record.evFields["vaultCipher"]?.stringValue,
              let item = try? PasswordVaultCrypto.decryptEntry(VaultItemInfo.self, value: raw, key: key),
              item.matches(record: record, vaultID: vaultID) else { return nil }
        return item
    }
    var body: some View {
        Section("Prywatne elementy") {
            Menu {
                Button("Notatka") { newEntry(.note) }
                Button("Karta płatnicza") { newEntry(.card) }
                Button("Zrób zdjęcie") { panel = .photo }
                Button("Nagraj film") { panel = .movie }
                Button("Nagraj głos") { panel = .voice }
                Divider()
                Button("Przenieś plik do sejfu") { moving = true; filePicker = true }
                Button("Przenieś ze Zdjęć") { moving = true; panel = .photos }
                Button("Zachowaj oryginał i dodaj plik") { moving = false; filePicker = true }
                Button("Zachowaj oryginał i dodaj ze Zdjęć") { moving = false; panel = .photos }
            } label: { Label("Dodaj do sejfu", systemImage: "plus.circle") }.disabled(busy)
            Button { initialURL = nil; panel = .browser } label: { Label("Przeglądarka prywatna", systemImage: "globe") }.disabled(busy)
            if busy { ProgressView("Zapisywanie i sprawdzanie pliku…") }
            if let message { Text(message).font(BrandFont.footnote) }
            ForEach(records) { record in
                if let item = info(record) {
                    Button {
                        selected = record; draft = item; panel = .details
                    } label: {
                        Label { VStack(alignment: .leading) {
                            Text(item.title); Text(item.kind.title).font(BrandFont.caption).foregroundStyle(.secondary)
                        } } icon: { Image(systemName: item.kind.symbol) }
                    }
                } else { Text("Nie można odczytać zaszyfrowanego elementu.").font(BrandFont.footnote) }
            }
        }
        .onChange(of: browserURL) { _, value in
            guard let value, (try? ensureUnlocked()) != nil else { return }
            initialURL = value; browserURL = nil; panel = .browser
        }
        .fileImporter(isPresented: $filePicker, allowedContentTypes: [.data]) { result in
            if case let .success(url) = result { let move = moving; Task { await importFile(url, move: move) } }
        }
        .sheet(item: $panel, onDismiss: { selected = nil; draft = nil; initialURL = nil }) { route in
            switch route {
            case .editor:
                if let draft {
                    VaultTypedEditor(value: draft) { edited in
                        try save(edited, original: selected); panel = nil
                    }
                }
            case .details:
                if let draft, let selected {
                    VaultItemDetail(item: draft, chunks: selected.attachments.map { store.photoURL($0.storageName) }, key: key, session: files,
                        edit: { edited in try save(edited, original: selected); panel = nil },
                        remove: {
                            try ensureUnlocked()
                            guard let current = store.record(selected.id),
                                  current.evFields["vaultCipher"] == selected.evFields["vaultCipher"] else { throw VaultItemIssue.changed }
                            store.delete(current)
                            guard store.record(current.id) == nil else { throw VaultItemIssue.save }
                            panel = nil
                        })
                }
            case .photo, .movie, .voice:
                VaultCapture(mode: route == .photo ? .photo : route == .movie ? .movie : .voice, session: files,
                    completed: { url, name in
                        panel = nil
                        Task {
                            defer { try? FileManager.default.removeItem(at: url) }
                            await report { _ = try await importProtected(url, name: name) }
                        }
                    }, dismiss: { panel = nil })
            case .photos:
                VaultPhotoPicker { result in
                    panel = nil
                    if let result { let move = moving; Task { await importPhoto(result, move: move) } }
                }
            case .browser:
                VaultPrivateBrowser(initialURL: initialURL, onDownload: { url, name in
                    _ = try await importProtected(url, name: name)
                })
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .evVaultDidLock)) { _ in
            panel = nil; filePicker = false; draft = nil; selected = nil; message = nil; initialURL = nil; browserURL = nil
        }
    }

    private func newEntry(_ kind: VaultItemKind) {
        selected = nil; draft = VaultItemInfo(id: UUID(), vaultID: vaultID, kind: kind); panel = .editor
    }
    private func ensureUnlocked() throws {
        try files.check()
        guard phase == .active, let config = store.record(vaultID),
              let encoded = config.evFields["vaultConfig"]?.stringValue,
              let data = encoded.data(using: .utf8) else { throw VaultItemIssue.locked }
        try PasswordVaultCrypto.verify(JSONDecoder().decode(PasswordVaultCrypto.Envelope.self, from: data), key: key)
    }
    private func save(_ info: VaultItemInfo, original: Record?, attachments: [EVAttachment] = []) throws {
        try ensureUnlocked()
        guard let id = UUID(uuidString: info.id), info.vaultID == vaultID.uuidString.lowercased(),
              !info.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw VaultItemIssue.save }
        let rowID = original?.id ?? id
        if original == nil, store.record(rowID) != nil { throw VaultItemIssue.changed }
        if let original, original.vaultItemDataID != info.id { throw VaultItemIssue.changed }
        var record = original ?? Record()
        record.id = rowID; record.title = "Element sejfu"; record.workspace = .home; record.kind = .note
        var fields = record.evFields
        fields["schemaVersion"] = .integer(2); fields["type"] = .string("note")
        fields["entity"] = .string("passwordVaultItem")
        fields["vaultCipher"] = .string(try PasswordVaultCrypto.encryptEntry(info, key: key))
        record.evFields = fields
        if original == nil { record.attachments = attachments }
        // Generic record merging may create a new UUID on conflict. The vault's
        // authenticated manifest is bound to its original UUID.
        if let original {
            guard let live = store.record(rowID), live.vaultItemDataID == info.id, live.evFields["vaultCipher"] == original.evFields["vaultCipher"] else { throw VaultItemIssue.changed }
            record.created = live.created
        }
        guard store.save(record) else { throw VaultItemIssue.save }
    }

    /// Commit after read-back authentication. A failure discards only the new
    /// encrypted files. No other writer observes a record with missing chunks.
    private func commit(_ prepared: VaultPreparedItem) throws {
        try ensureUnlocked()
        var installed: [URL] = []
        defer { prepared.discard() }
        do {
            let attachments = try prepared.chunks.map { chunk -> EVAttachment in
                let storage = UUID().uuidString.lowercased() + ".evfile", destination = store.photoURL(storage)
                try FileManager.default.moveItem(at: chunk, to: destination)
                installed.append(destination)
                return EVAttachment(storageName: storage, name: "Zaszyfrowany fragment")
            }
            try save(prepared.info, original: nil, attachments: attachments)
        } catch { for url in installed { try? FileManager.default.removeItem(at: url) }; throw error }
    }

    private func importProtected(_ url: URL, name: String) async throws -> VaultItemInfo {
        try ensureUnlocked()
        let session = files, vaultKey = key, identifier = vaultID
        let staged = try await Task.detached(priority: .userInitiated) {
            try VaultItemFiles.stage(url, name: name, vaultID: identifier, key: vaultKey, session: session)
        }.value
        do {
            try Task.checkCancellation(); try commit(staged); return staged.info
        } catch { staged.discard(); throw error }
    }

    /// Re-open both the committed manifest and its final chunk paths before a
    /// destructive move. Keep the original if storage or sync has changed.
    private func verifySaved(_ item: VaultItemInfo) async throws {
        try ensureUnlocked()
        guard let id = UUID(uuidString: item.id), let live = store.record(id), let data = live.evFields["vaultCipher"] else { throw VaultItemIssue.save }
        let vault = vaultID, dataURL = store.dataURL, directory = store.directory, lease = files, dataKey = key
        try await Task.detached(priority: .userInitiated) {
            let records = try JSONDecoder().decode([Record].self, from: Data(contentsOf: dataURL))
            guard let record = records.first(where: { $0.id == id }),
                  let cipher = record.evFields["vaultCipher"]?.stringValue,
                  data == .string(cipher) else { throw VaultItemIssue.changed }
            let manifest = try PasswordVaultCrypto.decryptEntry(VaultItemInfo.self, value: cipher, key: dataKey)
            guard manifest.matches(record: record, vaultID: vault), manifest.sha256 == item.sha256 else { throw VaultItemIssue.corrupted }
            try VaultItemFiles.verify(manifest, chunks: record.attachments.map { directory.appendingPathComponent($0.storageName) }, key: dataKey, session: lease)
        }.value
        try ensureUnlocked()
        guard store.record(id)?.evFields["vaultCipher"] == data else { throw VaultItemIssue.changed }
    }

    private func report(_ operation: () async throws -> Void) async {
        guard !busy else { return }
        busy = true; message = nil
        defer { busy = false }
        do { try await operation(); if message == nil { message = "Zapisano w sejfie." } }
        catch { if (try? files.check()) != nil { message = "Nie udało się zakończyć operacji. " + error.localizedDescription } }
    }

    private func importFile(_ source: URL, move: Bool) async {
        await report {
            try ensureUnlocked()
            let scoped = source.startAccessingSecurityScopedResource()
            defer { if scoped { source.stopAccessingSecurityScopedResource() } }
            let session = files, folder = store.directory, vaultKey = key, identifier = vaultID
            let staged = try await Task.detached(priority: .userInitiated) {
                var result: Result<VaultPreparedItem, Error>?, coordinatorError: NSError?
                NSFileCoordinator().coordinate(readingItemAt: source, options: [], error: &coordinatorError) { coordinated in
                    result = Result { try VaultItemFiles.stage(coordinated, name: source.lastPathComponent, vaultID: identifier, key: vaultKey, session: session) }
                }
                if let coordinatorError { throw coordinatorError }
                guard let result else { throw VaultItemIssue.unavailable }
                return try result.get()
            }.value
            defer { staged.discard() }
            try commit(staged)
            if move {
                do {
                    try await verifySaved(staged.info)
                    try await Task.detached(priority: .utility) {
                        try VaultItemFiles.removeImportedFile(source, info: staged.info, storeDirectory: folder, session: session)
                    }.value
                    message = "Przeniesiono do sejfu. Dostawca pliku może przechowywać oryginał w swoim koszu."
                } catch { message = "Zapisano w sejfie. Nie udało się usunąć oryginału." }
            }
        }
    }
    private func importPhoto(_ selection: PHPickerResult, move: Bool) async {
        await report {
            let source = try await VaultPhotoImport.original(selection, move: move, session: files)
            defer { try? FileManager.default.removeItem(at: source.file) }
            let item = try await importProtected(source.file, name: source.name)
            if move, source.canRemove {
                do {
                    try await verifySaved(item)
                    try await VaultPhotoImport.remove(source, session: files)
                    message = "Przeniesiono do sejfu. Aby usunąć oryginał od razu, opróżnij wybraną pozycję w albumie Ostatnio usunięte."
                } catch { message = "Zapisano w sejfie. Oryginał pozostał w Zdjęciach." }
            } else if move { message = "Zapisano dostępną wersję. Oryginał pozostaje w Zdjęciach, ponieważ nie można bezpiecznie przenieść wszystkich jego danych." }
        }
    }
}
