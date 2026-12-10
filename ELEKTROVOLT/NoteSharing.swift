import Foundation

enum NoteSharing {
    static func text(_ record: Record) -> String {
        var parts = [record.title, "\(record.workspace.rawValue) · \(record.kind.rawValue)"]
        if record.hasDate {
            let formatter = DateFormatter(); formatter.locale = Locale(identifier: "pl_PL"); formatter.dateFormat = "dd.MM.yyyy"
            parts.append("Termin: " + formatter.string(from: record.date) + (record.evFields["deadlineTime"]?.stringValue.map { ", godz. " + $0 } ?? ""))
        }
        if record.isAction { parts.append("Status: " + statusLabel(record)) }
        if !record.important.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { parts.append("Ważne informacje:\n" + record.important.trimmingCharacters(in: .whitespacesAndNewlines)) }
        let ip = IPAddressPlan.split(record.notes)
        let body = ip.body.trimmingCharacters(in: .whitespacesAndNewlines)
        if !body.isEmpty { parts.append(body) }
        if !ip.devices.isEmpty {
            parts.append("Adresacja IP:\n" + ip.devices.enumerated().map { i, d in
                "\(i + 1). " + (d.name.isEmpty ? "Urządzenie" : d.name) + " — " + (d.address.isEmpty ? "brak IP" : d.address) + (d.mask.isEmpty ? "" : " /" + d.mask.replacingOccurrences(of: "/", with: "")) + (d.gateway.isEmpty ? "" : ", brama " + d.gateway) + (d.note.isEmpty ? "" : " (" + d.note + ")")
            }.joined(separator: "\n"))
        }
        if !record.checkpoints.isEmpty {
            parts.append("Checklista (\(record.checkpoints.filter(\.done).count)/\(record.checkpoints.count)):\n" + record.checkpoints.map { "\($0.done ? "☑" : "☐") \($0.title)" }.joined(separator: "\n"))
        }
        return parts.joined(separator: "\n\n")
    }
    static func statusLabel(_ r: Record) -> String {
        if r.done { return "Wykonane" }
        switch r.evFields["taskStatus"]?.stringValue { case "progress": return "W toku"; case "blocked": return "Zablokowane"; default: return "Do zrobienia" }
    }
    /// Otwiera aplikację Mail z gotową wiadomością (temat = tytuł zadania).
    static func mailURL(_ record: Record) -> URL? {
        var components = URLComponents(); components.scheme = "mailto"; components.path = ""
        components.queryItems = [URLQueryItem(name: "subject", value: record.title), URLQueryItem(name: "body", value: text(record))]
        return components.url
    }
}

struct SharedContent: Identifiable {
    let id = UUID()
    let items: [Any]
}
