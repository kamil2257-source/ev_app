import Foundation
import CryptoKit

enum WidgetCloudSource {
    struct Result { let snapshot: WidgetSnapshot?; let message: String? }
    private static let endpoint = URL(string: "https://jehskotlexxhhgceuamn.supabase.co/rest/v1/rpc/ev_widget_snapshot")!
    private static let publishableKey = "sb_publishable_PrgArsO_MK2kSwfSWguvBA_oQK7Vr1u"
    static func load(code: String?) async -> Result {
        let token = (code ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if token.isEmpty {
            return Result(snapshot: WidgetStorage.read(), message: "Widżet nie jest połączony. Dotknij, aby otworzyć ustawienia.")
        }
        guard token.range(of: "^[A-Za-z0-9_-]{32}$", options: .regularExpression) != nil else {
            return Result(snapshot: nil, message: "Wklej cały kod z Ustawień aplikacji → Widżet zadań.")
        }
        let cached = cacheURL(token)
        do {
            var request = URLRequest(url: endpoint)
            request.httpMethod = "POST"; request.timeoutInterval = 12; request.cachePolicy = .reloadIgnoringLocalCacheData
            request.setValue(publishableKey, forHTTPHeaderField: "apikey")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: ["p_token": token])
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let response = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
            if response.statusCode == 404 {
                return Result(snapshot: nil, message: "Połączenie widżetu nie jest jeszcze aktywowane. Otwórz ustawienia w aplikacji.")
            }
            if [400, 401, 403].contains(response.statusCode) {
                if let cached { try? FileManager.default.removeItem(at: cached) }
                return Result(snapshot: nil, message: "Kod wygasł lub został wyłączony. Utwórz nowy w aplikacji.")
            }
            guard (200..<300).contains(response.statusCode) else { throw URLError(.badServerResponse) }
            let snapshot = try JSONDecoder().decode(WidgetSnapshot.self, from: data)
            if let cached { try? data.write(to: cached, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]) }
            return Result(snapshot: snapshot, message: nil)
        } catch {
            let snapshot = cached.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(WidgetSnapshot.self, from: $0) }
            return Result(snapshot: snapshot, message: snapshot == nil ? "Połącz z internetem, aby wczytać zadania." : "Ostatnia zapisana lista")
        }
    }
    private static func cacheURL(_ token: String) -> URL? {
        guard let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        let folder = root.appendingPathComponent("WidgetCache", isDirectory: true)
        guard (try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)) != nil else { return nil }
        let hash = SHA256.hash(data: Data(token.utf8)).map { String(format: "%02x", $0) }.joined()
        return folder.appendingPathComponent(hash + ".json")
    }
}
