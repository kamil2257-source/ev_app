import Foundation
import Combine
import Security

private struct SyncSession: Codable {
    struct User: Codable { var id: String; var email: String? }
    var access_token: String
    var refresh_token: String
    var expires_at: Double?
    var expires_in: Double?
    var user: User
}
struct SyncEnvelope: Codable {
    var id: UUID
    var revision: Int
    var payload: Record?
    var deleted: Bool
    var mutation_id: UUID?
}
private struct SyncCache: Codable {
    var owner: String?
    var cursor = 0
    var rows: [String: SyncEnvelope] = [:]
    var uploaded: Set<String> = []
}
private struct SyncChange: Codable {
    var id: UUID
    var base: Int
    var payload: Record?
    var deleted: Bool
    var mutation_id = UUID()
}
private struct SyncExchange: Codable { var cursor: Int; var rows: [SyncEnvelope]; var conflicts: [SyncEnvelope] }
private enum SyncKeychain {
    static let service = "pl.elektrovolt.serwis.sync"
    static func read() throws -> Data? {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: "session", kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
        return result as? Data
    }
    static func write(_ data: Data) throws {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: "session"]
        let update = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if update == errSecSuccess { return }
        guard update == errSecItemNotFound else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(update)) }
        var item = query; item[kSecValueData as String] = data; item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(item as CFDictionary, nil)
        guard status == errSecSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
    }
    static func clear() { SecItemDelete([kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: "session"] as CFDictionary) }
}
@MainActor
final class CloudSync: ObservableObject {
    @Published private(set) var connected = false
    @Published private(set) var busy = false
    @Published private(set) var email = ""
    @Published private(set) var message = "Zaloguj się tym samym kontem na iPhonie i komputerze."
    @Published private(set) var lastSync: Date?
    private weak var store: Store?
    private var session: SyncSession?
    private var cache = SyncCache()
    private var cacheFailed = false
    private var timer: Task<Void, Never>?
    private var debounce: Task<Void, Never>?
    private let url = "https://jehskotlexxhhgceuamn.supabase.co"
    private let key = "sb_publishable_PrgArsO_MK2kSwfSWguvBA_oQK7Vr1u"
    private var stateURL: URL { store!.directory.appendingPathComponent("sync-state.json") }
    init(store: Store) {
        self.store = store
        guard !AppRelease.isUITesting else { return }
        do { if FileManager.default.fileExists(atPath: stateURL.path) { cache = try JSONDecoder().decode(SyncCache.self, from: Data(contentsOf: stateURL)) } }
        catch { cacheFailed = true; message = "Nie można odczytać stanu synchronizacji. Dane lokalne są zachowane." }
        do { if let data = try SyncKeychain.read() { session = try JSONDecoder().decode(SyncSession.self, from: data); connected = true; email = session?.user.email ?? "" } }
        catch { message = "Zaloguj się ponownie do synchronizacji." }
    }
    private func persist() throws { try JSONEncoder().encode(cache).write(to: stateURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]) }
    private func accept(_ next: SyncSession) throws {
        guard cache.owner == nil || cache.owner == next.user.id else { throw failure("Ta baza jest połączona z innym kontem. Użyj poprzedniego adresu e-mail.") }
        var next = next; next.expires_at = next.expires_at ?? Date().timeIntervalSince1970 + (next.expires_in ?? 3600)
        try SyncKeychain.write(JSONEncoder().encode(next)); session = next; cache.owner = next.user.id
        try persist(); connected = true; email = next.user.email ?? ""
    }
    private func failure(_ text: String) -> NSError { NSError(domain: "ELEKTROVOLT.Sync", code: 1, userInfo: [NSLocalizedDescriptionKey: text]) }
    func createWidgetCode() async throws -> String {
        guard connected else { throw failure("Najpierw zaloguj się do synchronizacji.") }
        var bytes = [UInt8](repeating: 0, count: 24)
        let status = bytes.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, $0.count, $0.baseAddress!) }
        guard status == errSecSuccess else { throw failure("Nie udało się utworzyć kodu widżetu.") }
        let token = Data(bytes).base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
        _ = try await request("/rest/v1/rpc/ev_widget_pair", method: "POST", body: JSONSerialization.data(withJSONObject: ["p_token": token]))
        return token
    }
    func revokeWidgetCode() async throws {
        _ = try await request("/rest/v1/rpc/ev_widget_revoke", method: "POST", body: Data("{}".utf8))
    }
    private func refresh() async throws {
        guard let current = session else { throw failure("Zaloguj się do synchronizacji.") }
        if (current.expires_at ?? 0) > Date().timeIntervalSince1970 + 60 { return }
        let data = try await request("/auth/v1/token?grant_type=refresh_token", method: "POST", body: JSONSerialization.data(withJSONObject: ["refresh_token": current.refresh_token]), authenticated: false)
        try accept(JSONDecoder().decode(SyncSession.self, from: data))
    }
    private func request(_ path: String, method: String = "GET", body: Data? = nil, file: URL? = nil, authenticated: Bool = true) async throws -> Data {
        if authenticated { try await refresh() }
        guard let target = URL(string: url + path) else { throw failure("Nieprawidłowy adres synchronizacji.") }
        var request = URLRequest(url: target)
        request.httpMethod = method; request.timeoutInterval = 60
        request.setValue(key, forHTTPHeaderField: "apikey")
        if authenticated, let session { request.setValue("Bearer " + session.access_token, forHTTPHeaderField: "Authorization") }
        if body != nil { request.setValue("application/json", forHTTPHeaderField: "Content-Type"); request.httpBody = body }
        if file != nil { request.setValue("image/jpeg", forHTTPHeaderField: "Content-Type"); request.setValue("true", forHTTPHeaderField: "x-upsert") }
        let result: (Data, URLResponse)
        if let file { result = try await URLSession.shared.upload(for: request, fromFile: file) } else { result = try await URLSession.shared.data(for: request) }
        guard let response = result.1 as? HTTPURLResponse, (200..<300).contains(response.statusCode) else {
            let info = (try? JSONSerialization.jsonObject(with: result.0)) as? [String: Any]
            let message = info?["msg"] as? String ?? info?["message"] as? String ?? info?["error_description"] as? String ?? "Nie udało się połączyć z synchronizacją."
            if path.contains("ev_widget_") && (result.1 as? HTTPURLResponse)?.statusCode == 404 { throw failure("Połączenie widżetu kodem nie jest jeszcze aktywowane. Pozostałe funkcje synchronizacji działają bez zmian.") }
            let translated = ["Invalid login credentials": "Nieprawidłowy e-mail lub hasło do EV app.", "Email not confirmed": "Potwierdź adres e-mail w otrzymanej wiadomości, a potem zaloguj się.", "User already registered": "To konto już istnieje. Wybierz Zaloguj.", "Email rate limit exceeded": "Wysłano już wiadomość potwierdzającą. Sprawdź pocztę i folder Spam; ponów później."]
            throw failure(translated[message] ?? message)
        }
        return result.0
    }
    func login(email: String, password: String, signup: Bool) async {
        guard !busy else { return }; busy = true
        do {
            guard email.contains("@"), password.count >= 8 else { throw failure("Podaj e-mail i hasło (minimum 8 znaków).") }
            let body = try JSONSerialization.data(withJSONObject: ["email": email.trimmingCharacters(in: .whitespacesAndNewlines), "password": password])
            let data = try await request(signup ? "/auth/v1/signup" : "/auth/v1/token?grant_type=password", method: "POST", body: body, authenticated: false)
            if let next = try? JSONDecoder().decode(SyncSession.self, from: data) { try accept(next); message = "Połączono konto." }
            else { message = "Sprawdź pocztę i potwierdź adres e-mail. Następnie wróć i wybierz Zaloguj." }
        } catch { message = error.localizedDescription }
        busy = false
        if connected { start(); await synchronize() }
    }
    func logout() { stop(); debounce?.cancel(); SyncKeychain.clear(); session = nil; connected = false; email = ""; message = "Synchronizacja jest wyłączona. Dane lokalne pozostają na iPhonie." }
    func start() {
        guard connected else { return }; stop()
        timer = Task { [weak self] in
            while !Task.isCancelled {
                await self?.synchronize()
                do { try await Task.sleep(for: .seconds(30)) } catch { return }
            }
        }
    }
    func stop() { timer?.cancel(); timer = nil }
    func localChanged() {
        guard connected else { return }; debounce?.cancel()
        debounce = Task { [weak self] in do { try await Task.sleep(for: .milliseconds(500)) } catch { return }; await self?.synchronize() }
    }
    func synchronize() async {
        guard connected, !busy, !cacheFailed, let store, store.canSynchronize else { return }
        busy = true; message = "Synchronizowanie…"
        defer { busy = false }
        do {
            while true {
                var changes: [SyncChange] = []
                let local = Dictionary(uniqueKeysWithValues: store.records.map { ($0.id.uuidString, $0) })
                for id in Set(local.keys).union(cache.rows.keys).sorted() {
                    let row = cache.rows[id], current = local[id], base = row?.deleted == true ? nil : row?.payload
                    if !RecordMerger.equal(current, base), let uuid = UUID(uuidString: id) { changes.append(SyncChange(id: uuid, base: row?.revision ?? 0, payload: current, deleted: current == nil)) }
                    if changes.count == 100 { break }
                }
                if changes.isEmpty {
                    let data = try await request("/rest/v1/ev_sync_heads?select=revision")
                    let heads = try JSONDecoder().decode([[String: Int]].self, from: data)
                    if (heads.first?["revision"] ?? 0) == cache.cursor { break }
                }
                for change in changes { for name in change.payload?.managedFiles ?? [] {
                    if cache.uploaded.contains(name) { continue }
                    let file = store.photoURL(name)
                    if !FileManager.default.fileExists(atPath: file.path), cache.rows[change.id.uuidString]?.payload?.managedFiles.contains(name) == true { continue }
                    guard let session else { throw failure("Zaloguj się ponownie.") }
                    _ = try await request("/storage/v1/object/ev-photos/" + session.user.id + "/" + name, method: "POST", file: file)
                    cache.uploaded.insert(name); try persist()
                } }
                struct Payload: Codable { var p_cursor: Int; var p_changes: [SyncChange] }
                let data = try await request("/rest/v1/rpc/ev_sync_exchange", method: "POST", body: JSONEncoder().encode(Payload(p_cursor: cache.cursor, p_changes: changes)))
                let response = try JSONDecoder().decode(SyncExchange.self, from: data)
                var incoming: [String: SyncEnvelope] = [:]
                for row in response.rows + response.conflicts { incoming[row.id.uuidString] = row }
                var staged: [(URL, URL)] = []
                defer { for (temporary, _) in staged { try? FileManager.default.removeItem(at: temporary) } }
                for row in incoming.values where !row.deleted { for name in row.payload?.managedFiles ?? [] {
                    guard !name.contains("/"), !name.contains("\\"), !name.contains(".."), (name.hasSuffix(".jpg") || EVAttachment.isSafe(name)) else { throw failure("Nieprawidłowe zdjęcie w synchronizacji.") }
                    let file = store.photoURL(name)
                    if FileManager.default.fileExists(atPath: file.path) || staged.contains(where: { $0.1 == file }) { continue }
                    guard let session else { throw failure("Zaloguj się ponownie.") }
                    let data = try await request("/storage/v1/object/authenticated/ev-photos/" + session.user.id + "/" + name)
                    let temporary = file.appendingPathExtension("sync-download"); try data.write(to: temporary, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]); staged.append((temporary, file))
                } }
                var current = Dictionary(uniqueKeysWithValues: store.records.map { ($0.id.uuidString, $0) })
                var conflictCount = 0
                for (id, row) in incoming {
                    let sent = changes.first { $0.id == row.id && $0.mutation_id == row.mutation_id }
                    let base = sent != nil ? sent?.payload : (cache.rows[id]?.deleted == true ? nil : cache.rows[id]?.payload)
                    let here = current[id], remote = row.deleted ? nil : row.payload
                    let merged = try RecordMerger.merge(base: base, local: here, remote: remote)
                    if merged.conflict {
                        if let here { var copy = here.conflictCopy(); copy.created = Date(); current[copy.id.uuidString] = copy }
                        current[id] = remote; conflictCount += 1
                    } else { current[id] = merged.record }
                }
                for (temporary, file) in staged where !FileManager.default.fileExists(atPath: file.path) { try FileManager.default.moveItem(at: temporary, to: file) }
                guard store.applySynchronizedRecords(Array(current.values)) else { throw failure("Nie zapisano pobranych zmian. Spróbuj ponownie.") }
                for (id, row) in incoming { cache.rows[id] = row }; cache.cursor = response.cursor; try persist()
                if conflictCount > 0 { message = "Wpis edytowano równocześnie. Zachowano kopię zmiany." }
                if changes.isEmpty && incoming.count < 1000 { break }
            }
            lastSync = Date(); if message == "Synchronizowanie…" { message = "Dane zsynchronizowane." }
        } catch { message = "Dane są zapisane na iPhonie. " + error.localizedDescription }
    }
}
