import Foundation

enum FinanceImport {
    struct Envelope: Decodable { let format: String; let version: Int; let sourceName: String; let entries: [Entry] }
    struct Entry: Decodable {
        let id: UUID; let title: String; let kind: String; let day: String; let precision: String
        let category: String?
        let amountCents: Int64; let note: String; let source: String; let earnedMonth: String?
    }
    enum Failure: LocalizedError {
        case invalid, collision
        var errorDescription: String? { self == .invalid ? "Nieprawidłowy plik danych finansowych EV app. Żadne wpisy nie zostały dodane." : "Identyfikator koliduje z innymi danymi. Import został przerwany." }
    }
    static func records(_ data: Data) throws -> [Record] {
        let file = try JSONDecoder().decode(Envelope.self, from: data)
        guard file.format == "ev-finance-import", file.version == 1, !file.entries.isEmpty else { throw Failure.invalid }
        var ids = Set<UUID>()
        let date = DateFormatter(); date.calendar = Calendar(identifier: .gregorian); date.locale = Locale(identifier: "en_US_POSIX"); date.dateFormat = "yyyy-MM-dd"; date.isLenient = false; date.timeZone = TimeZone(secondsFromGMT: 0)
        return try file.entries.map { e in
            guard ids.insert(e.id).inserted, !e.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  ["salary", "income", "expense"].contains(e.kind), ["day", "month"].contains(e.precision),
                  e.amountCents > 0, e.amountCents <= 999999999999,
                  let d = date.date(from: e.day), date.string(from: d) == e.day,
                  e.precision != "month" || e.day.hasSuffix("-01") else { throw Failure.invalid }
            var r = Record(); r.id = e.id; r.workspace = .home; r.kind = .note; r.title = e.title.trimmingCharacters(in: .whitespacesAndNewlines); r.notes = e.note; r.created = d; r.date = d; r.reminderDate = d.addingTimeInterval(3600)
            r.evFields = ["entity": .string("homeFinance"), "financeKind": .string(e.kind), "financeDay": .string(e.day), "amountCents": .integer(e.amountCents), "datePrecision": .string(e.precision), "financeCategory": .string(e.category ?? "Pozostałe"), "importSource": .string(e.source), "importFile": .string(file.sourceName), "earnedMonth": .string(e.earnedMonth ?? "")]
            return r
        }
    }
    static func additions(_ incoming: [Record], to existing: [Record]) throws -> [Record] {
        var added: [Record] = []
        for r in incoming {
            if let old = existing.first(where: { $0.id == r.id }) {
                guard old.workspace == .home, old.evFields["entity"]?.stringValue == "homeFinance", old.evFields["importSource"] == r.evFields["importSource"] else { throw Failure.collision }
            } else { added.append(r) }
        }
        return added
    }
}
