import Foundation

/// Termin z godziną i przypomnienie „X minut/godzin przed terminem”.
/// Ten sam zapis w polu ev czyta Windows: deadlineTime "HH:MM", reminderLeadMinutes, reminderLeadUnit "min"/"h".
struct ReminderLead: Equatable {
    var amount: Int
    var unit: String
    static func minutes(_ amount: Int, unit: String) -> Int { unit == "h" ? amount * 60 : amount }
    var minutes: Int { Self.minutes(amount, unit: unit) }
    init(amount: Int, unit: String) { self.amount = amount; self.unit = unit == "h" ? "h" : "min" }
    init?(record: Record) {
        guard let total = record.evFields["reminderLeadMinutes"]?.integerValue ?? record.evFields["reminderLeadMinutes"]?.numberAsInt, total > 0 else { return nil }
        let unit = record.evFields["reminderLeadUnit"]?.stringValue == "h" && total % 60 == 0 ? "h" : "min"
        self.init(amount: unit == "h" ? Int(total / 60) : Int(total), unit: unit)
    }
    static func timeText(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }
    struct Failure: LocalizedError { let errorDescription: String? }
    /// Normalizuje termin i wylicza datę przypomnienia. Bez godziny termin zapisuje się na 12:00 (jak w Windows).
    static func apply(to record: inout Record, hasTime: Bool, lead: ReminderLead?, calendar: Calendar = .current) throws {
        var fields = record.evFields
        if record.hasDate {
            if hasTime { fields["deadlineTime"] = .string(timeText(record.date, calendar: calendar)) }
            else {
                fields.removeValue(forKey: "deadlineTime")
                record.date = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: record.date) ?? record.date
            }
        } else { fields.removeValue(forKey: "deadlineTime") }
        if let lead {
            guard (1...999).contains(lead.amount) else { throw Failure(errorDescription: "Podaj wyprzedzenie od 1 do 999.") }
            guard record.hasDate else { throw Failure(errorDescription: "Przypomnienie z wyprzedzeniem wymaga terminu.") }
            guard hasTime else { throw Failure(errorDescription: "Podaj godzinę terminu, aby liczyć przypomnienie z wyprzedzeniem.") }
            fields["reminderLeadMinutes"] = .integer(Int64(lead.minutes))
            fields["reminderLeadUnit"] = .string(lead.unit)
            record.reminderDate = record.date.addingTimeInterval(-Double(lead.minutes) * 60)
        } else {
            fields.removeValue(forKey: "reminderLeadMinutes"); fields.removeValue(forKey: "reminderLeadUnit")
        }
        record.ev = fields.isEmpty && record.ev == nil ? nil : .object(fields)
    }
    static func describe(_ record: Record) -> String? {
        guard let lead = ReminderLead(record: record) else { return nil }
        return lead.unit == "h" ? "\(lead.amount) godz. przed terminem" : "\(lead.amount) min przed terminem"
    }
}
extension EVJSONValue {
    var numberAsInt: Int64? { if case .number(let value) = self, value.rounded() == value { return Int64(value) }; return nil }
}
