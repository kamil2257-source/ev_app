import Foundation

struct PlannerDay: Identifiable {
    let date: Date
    let key: String
    let number: Int
    let inMonth: Bool
    var id: String { key }
}
struct PlannerOccurrence: Identifiable {
    let entry: Record
    let day: String
    var time: Date
    var deadline: Bool
    var reminder: Bool
    var id: String { entry.id.uuidString + "@" + day }
}
enum PlannerCalendar {
    static var calendar: Calendar { var value = Calendar(identifier: .gregorian); value.locale = Locale(identifier: "pl_PL"); value.timeZone = .current; return value }
    static func key(_ date: Date) -> String { let p = calendar.dateComponents([.year, .month, .day], from: date); return String(format: "%04d-%02d-%02d", p.year ?? 2001, p.month ?? 1, p.day ?? 1) }
    static func date(year: Int, month: Int, day: Int = 1) -> Date? {
        guard (1900...2100).contains(year), (1...12).contains(month) else { return nil }
        guard let value = calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12)), calendar.component(.month, from: value) == month else { return nil }; return value
    }
    static func days(year: Int, month: Int) -> [PlannerDay] {
        guard let first = date(year: year, month: month) else { return [] }
        let offset = (calendar.component(.weekday, from: first) + 5) % 7
        return (0..<42).compactMap { index in
            guard let value = calendar.date(byAdding: .day, value: index - offset, to: first) else { return nil }
            return PlannerDay(date: value, key: key(value), number: calendar.component(.day, from: value), inMonth: calendar.component(.month, from: value) == month)
        }
    }
    static func events(records: [Record], workspace: Workspace) -> [PlannerOccurrence] {
        var grouped: [String: PlannerOccurrence] = [:]
        for entry in records where entry.workspace == workspace && !entry.done && entry.workHours == nil {
            let candidates: [(Bool, Bool, Date)] = [(entry.hasDate, false, entry.date), (entry.reminderEnabled, true, entry.reminderDate)]
            for (enabled, alarm, value) in candidates where enabled && value.timeIntervalSinceReferenceDate.isFinite {
                let day = key(value), id = entry.id.uuidString + "@" + day
                var occurrence = grouped[id] ?? PlannerOccurrence(entry: entry, day: day, time: value, deadline: false, reminder: false)
                if alarm { occurrence.reminder = true } else { occurrence.deadline = true }
                occurrence.time = min(occurrence.time, value); grouped[id] = occurrence
            }
        }
        return grouped.values.sorted {
            if $0.day != $1.day { return $0.day < $1.day }
            if $0.time != $1.time { return $0.time < $1.time }
            return $0.entry.title.localizedStandardCompare($1.entry.title) == .orderedAscending
        }
    }
}
