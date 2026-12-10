import Foundation

struct WorkHours: Codable, Equatable {
    var day: String
    var kind: String = "work"
    var start = "07:00"
    var end = "16:00"
    var minutes = 540
    var note: String? = nil
    static let kinds = ["work", "leave", "off", "sick"]
    static let labels = ["work": "Praca", "leave": "U — Urlop", "off": "Wolne", "sick": "L4 — Chorobowe"]
    static var calendar: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(secondsFromGMT: 0)!; return c }
    static func count(year: Int, month: Int) -> Int {
        guard (1900...2100).contains(year), (1...12).contains(month), let date = calendar.date(from: DateComponents(year: year, month: month, day: 1)) else { return 0 }
        return calendar.range(of: .day, in: .month, for: date)?.count ?? 0
    }
    static func key(year: Int, month: Int, day: Int) -> String { String(format: "%04d-%02d-%02d", year, month, day) }
    static func date(_ day: String) -> Date? {
        let p = day.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3, count(year: p[0], month: p[1]) > 0, (1...count(year: p[0], month: p[1])).contains(p[2]), key(year: p[0], month: p[1], day: p[2]) == day else { return nil }
        return calendar.date(from: DateComponents(year: p[0], month: p[1], day: p[2], hour: 12))
    }
    static func clock(_ text: String) -> Int? {
        guard text.range(of: "^([01][0-9]|2[0-3]):[0-5][0-9]$", options: .regularExpression) != nil else { return nil }
        let p = text.split(separator: ":").compactMap { Int($0) }; return p[0] * 60 + p[1]
    }
    static func duration(_ start: String, _ end: String) -> Int? {
        guard let a = clock(start), let b = clock(end), a != b else { return nil }; return (b - a + 1440) % 1440
    }
    var valid: Bool { Self.date(day) != nil && Self.kinds.contains(kind) && (0...1440).contains(minutes) && (kind == "work" ? Self.duration(start, end) != nil : start.isEmpty && end.isEmpty) }
    var recordID: UUID { UUID(uuidString: "45564852-0000-4000-8000-0000" + day.replacingOccurrences(of: "-", with: ""))! }
    var label: String { kind == "work" ? start + "–" + end : kind == "leave" ? "U" : kind == "sick" ? "L4" : "Wolne" }
    static func format(_ minutes: Int) -> String { (Double(minutes) / 60).formatted(.number.precision(.fractionLength(0...2)).locale(Locale(identifier: "pl_PL"))) }
    func record(existing: Record? = nil) -> Record {
        var r = existing ?? Record(); if existing == nil { r.id = recordID }
        r.workspace = .work; r.kind = .note; r.workHours = self
        r.title = "Godziny pracy " + day.split(separator: "-").reversed().joined(separator: ".")
        r.notes = label + " · " + Self.format(minutes) + " godz." + (note.map { "\n\n" + $0 } ?? "")
        r.hasDate = false; r.reminderEnabled = false; return r
    }
    static func records(_ records: [Record], day: String) -> [Record] {
        let canonical = UUID(uuidString: "45564852-0000-4000-8000-0000" + day.replacingOccurrences(of: "-", with: ""))
        return records.filter { $0.workspace == .work && $0.workHours?.day == day }.sorted {
            if ($0.id == canonical) != ($1.id == canonical) { return $0.id == canonical }
            if $0.created != $1.created { return $0.created < $1.created }; return $0.id.uuidString < $1.id.uuidString
        }
    }
}

extension WorkHours {
    private enum CodingKeys: String, CodingKey { case day, kind, start, end, minutes, note }
    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encodeIfPresent(note, forKey: .note)
        try values.encode(day, forKey: .day); try values.encode(kind, forKey: .kind)
        try values.encode(start, forKey: .start); try values.encode(end, forKey: .end); try values.encode(minutes, forKey: .minutes)
    }
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        day = try values.decode(String.self, forKey: .day)
        kind = try values.decode(String.self, forKey: .kind)
        start = try values.decode(String.self, forKey: .start)
        end = try values.decode(String.self, forKey: .end)
        minutes = try values.decode(Int.self, forKey: .minutes)
        note = try values.decodeIfPresent(String.self, forKey: .note)
        guard valid else { throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Niepoprawna data lub godziny pracy")) }
    }
}

/// Ogólna notatka do miesiąca (Godziny pracy) — jeden wpis Praca/Notatka na miesiąc, ten sam co w Windows.
enum WorkMonthNote {
    static func id(year: Int, month: Int) -> UUID { UUID(uuidString: String(format: "4D4F4E54-0000-4000-8000-0000%04d%02d00", year, month))! }
    static func text(_ records: [Record], year: Int, month: Int) -> String {
        let key = id(year: year, month: month)
        return records.first { $0.id == key && $0.evFields["entity"]?.stringValue == "workMonthNote" }?.notes ?? ""
    }
    static func record(existing: Record?, year: Int, month: Int, monthName: String, text: String) -> Record {
        var r = existing ?? Record(); r.id = id(year: year, month: month); r.workspace = .work; r.kind = .note
        r.title = "Notatki do miesiąca — \(monthName) \(year)"; r.notes = text
        var f = r.evFields; f["entity"] = .string("workMonthNote"); f["month"] = .string(String(format: "%04d-%02d", year, month)); r.ev = .object(f)
        return r
    }
}
