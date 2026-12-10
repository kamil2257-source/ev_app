import Foundation

/// Finanse 3.0: budżet miesięczny i płatności cykliczne. Ten sam zapis co Windows (src/home-finance.js):
/// budżet: Dom/Notatka, id 42554447-0000-4000-8000-000000000001, ev {entity: homeBudget, monthlyLimitCents, categoryLimits}
/// płatność: Dom/Notatka, ev {entity: homePayment, amountCents, dueDay, anchorDay, repeat, remindDays, financeCategory, lastPaidDay?}
enum FinancePlan {
    static let budgetID = UUID(uuidString: "42554447-0000-4000-8000-000000000001")!
    static let repeats: [(String, String)] = [("monthly", "Co miesiąc"), ("quarterly", "Co kwartał"), ("yearly", "Co rok"), ("once", "Jednorazowo")]
    static func repeatLabel(_ key: String) -> String { repeats.first { $0.0 == key }?.1 ?? key }
    static func isBudget(_ r: Record) -> Bool { r.workspace == .home && r.evFields["entity"]?.stringValue == "homeBudget" }
    static func isPayment(_ r: Record) -> Bool { r.workspace == .home && r.evFields["entity"]?.stringValue == "homePayment" }
    static func int(_ v: EVJSONValue?) -> Int64 { v?.integerValue ?? v?.numberAsInt ?? 0 }

    private static var utc: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }
    static func parts(_ day: String) -> (Int, Int, Int)? {
        let p = day.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3, let d = utc.date(from: DateComponents(year: p[0], month: p[1], day: p[2])), utc.component(.day, from: d) == p[2] else { return nil }
        return (p[0], p[1], p[2])
    }
    static func addMonths(_ day: String, _ n: Int, anchor: Int? = nil) -> String? {
        guard let p = parts(day) else { return nil }
        let (y, m, d0) = p
        let d = (anchor.map { (1...31).contains($0) } ?? false) ? anchor! : d0
        guard let first = utc.date(from: DateComponents(year: y, month: m + n, day: 1)) else { return nil }
        let c = utc.dateComponents([.year, .month], from: first)
        let last = utc.range(of: .day, in: .month, for: first)?.count ?? 28
        return String(format: "%04d-%02d-%02d", c.year ?? y, c.month ?? m, min(d, last))
    }
    static func nextDue(_ day: String, repeat r: String, anchor: Int? = nil) -> String? {
        switch r { case "monthly": return addMonths(day, 1, anchor: anchor); case "quarterly": return addMonths(day, 3, anchor: anchor); case "yearly": return addMonths(day, 12, anchor: anchor); default: return nil }
    }
    static func daysBetween(_ a: String, _ b: String) -> Int {
        guard let p = parts(a), let q = parts(b),
              let x = utc.date(from: DateComponents(year: p.0, month: p.1, day: p.2)), let y = utc.date(from: DateComponents(year: q.0, month: q.1, day: q.2)) else { return 0 }
        return utc.dateComponents([.day], from: x, to: y).day ?? 0
    }
    /// 9:00 czasu lokalnego, remindDays przed terminem (jak Windows).
    static func reminderDate(dueDay: String, remindDays: Int, calendar: Calendar = .current) -> Date? {
        guard let p = parts(dueDay) else { return nil }
        return calendar.date(from: DateComponents(year: p.0, month: p.1, day: p.2 - remindDays, hour: 9))
    }
    enum Level: String { case none, ok, warn, over }
    struct CategoryStatus: Identifiable { let name: String; let limit: Int64; let spent: Int64; let level: Level; var id: String { name } }
    struct BudgetStatus { let limit: Int64; let spent: Int64; let level: Level; let categories: [CategoryStatus]; var left: Int64 { limit - spent }; var percent: Int { limit > 0 ? Int((Double(spent) / Double(limit) * 100).rounded()) : 0 } }
    static func level(_ used: Int64, _ limit: Int64) -> Level { limit <= 0 ? .none : used > limit ? .over : Double(used) >= Double(limit) * 0.8 ? .warn : .ok }
    static func budgetStatus(_ records: [Record], month: String) -> BudgetStatus {
        let budget = records.first(where: isBudget)
        var spent: Int64 = 0, byCategory: [String: Int64] = [:]
        for r in records where r.workspace == .home && r.evFields["entity"]?.stringValue == "homeFinance" && r.evFields["financeKind"]?.stringValue == "expense" && (r.evFields["financeDay"]?.stringValue ?? "").hasPrefix(month + "-") {
            let a = int(r.evFields["amountCents"]); spent += a; byCategory[r.evFields["financeCategory"]?.stringValue ?? "Pozostałe", default: 0] += a
        }
        let limit = budget.map { int($0.evFields["monthlyLimitCents"]) } ?? 0
        var cats: [CategoryStatus] = []
        if case .object(let limits)? = budget?.evFields["categoryLimits"] {
            for (name, value) in limits.sorted(by: { $0.key < $1.key }) { let l = int(value); if l > 0 { let s = byCategory[name] ?? 0; cats.append(CategoryStatus(name: name, limit: l, spent: s, level: level(s, l))) } }
        }
        return BudgetStatus(limit: limit, spent: spent, level: level(spent, limit), categories: cats)
    }
    static func budgetRecord(existing: Record?, monthlyLimit: Int64, categoryLimits: [String: Int64]) -> Record {
        var r = existing ?? Record(); r.id = budgetID; r.workspace = .home; r.kind = .note; r.title = "Budżet miesięczny"
        var f = r.evFields; f["entity"] = .string("homeBudget"); f["monthlyLimitCents"] = .integer(monthlyLimit)
        f["categoryLimits"] = .object(categoryLimits.filter { $0.value > 0 }.mapValues { .integer($0) }); r.ev = .object(f); return r
    }
    static func paymentRecord(existing: Record?, title: String, amount: Int64, dueDay: String, repeat rep: String, remindDays: Int, category: String, notes: String, notify: Bool = true) -> Record {
        var r = existing ?? Record(); r.workspace = .home; r.kind = .note; r.title = title; r.notes = notes; r.done = false
        var f = r.evFields; f["entity"] = .string("homePayment"); f["amountCents"] = .integer(amount); f["dueDay"] = .string(dueDay)
        f["anchorDay"] = .integer(Int64(parts(dueDay)?.2 ?? 1)); f["repeat"] = .string(rep); f["remindDays"] = .integer(Int64(remindDays)); f["financeCategory"] = .string(category)
        if (f["startMonth"]?.stringValue ?? "").isEmpty { f["startMonth"] = .string(String(dueDay.prefix(7))) }
        r.ev = .object(f); r.reminderEnabled = notify
        if let date = reminderDate(dueDay: dueDay, remindDays: remindDays) { r.reminderDate = date }
        return r
    }
    /// „Zapłacone”: wydatek za miesiąc bieżącego terminu (bez drugiego wpisu za ten sam miesiąc) + kolejny termin.
    static func pay(_ payment: Record, records: [Record] = [], today: String) -> (expense: Record?, updated: Record) {
        settle(payment, records: records, period: String(str(payment, "dueDay").prefix(7)), today: today)
    }

    // ---- 3.1.1: stałe wydatki (jak src/home-finance.js). Wydatek należy do okresu paymentPeriod = RRRR-MM; w okresie najwyżej jeden. ----
    static func str(_ r: Record, _ key: String) -> String { r.evFields[key]?.stringValue ?? "" }
    static func step(_ rep: String) -> Int { ["monthly": 1, "quarterly": 3, "yearly": 12][rep] ?? 0 }
    static func monthIndex(_ m: String) -> Int { let p = m.split(separator: "-").compactMap { Int($0) }; return p.count >= 2 ? p[0] * 12 + p[1] - 1 : 0 }
    static func skipMonths(_ r: Record) -> [String] { if case .array(let a)? = r.evFields["skipMonths"] { return a.compactMap(\.stringValue) }; return [] }
    static func startMonth(_ r: Record) -> String { let s = str(r, "startMonth"); return s.isEmpty ? String(str(r, "dueDay").prefix(7)) : s }
    static func occurs(_ r: Record, in month: String) -> Bool {
        let diff = monthIndex(month) - monthIndex(startMonth(r)); guard diff >= 0 else { return false }
        let s = step(str(r, "repeat")); return s > 0 ? diff % s == 0 : diff == 0
    }
    static func occurrenceDay(_ r: Record, month: String) -> String {
        let a = Int(int(r.evFields["anchorDay"])); let anchor = (1...31).contains(a) ? a : (parts(str(r, "dueDay"))?.2 ?? 1)
        let p = month.split(separator: "-").compactMap { Int($0) }
        guard p.count == 2, let first = utc.date(from: DateComponents(year: p[0], month: p[1], day: 1)) else { return month + "-01" }
        let last = utc.range(of: .day, in: .month, for: first)?.count ?? 28
        return month + String(format: "-%02d", min(anchor, last))
    }
    static func linkedExpenses(_ records: [Record], paymentID: UUID, month: String) -> [Record] {
        records.filter { r in
            guard r.evFields["entity"]?.stringValue == "homeFinance", r.evFields["financeKind"]?.stringValue == "expense",
                  str(r, "paymentID").uppercased() == paymentID.uuidString.uppercased() else { return false }
            let period = str(r, "paymentPeriod"); return period.isEmpty ? str(r, "financeDay").hasPrefix(month + "-") : period == month
        }
    }
    private static func advance(_ u: inout Record, past month: String) {
        var f = u.evFields
        while String((f["dueDay"]?.stringValue ?? "").prefix(7)) <= month {
            guard let next = nextDue(f["dueDay"]?.stringValue ?? "", repeat: f["repeat"]?.stringValue ?? "once", anchor: Int(int(f["anchorDay"]))) else { u.done = true; u.reminderEnabled = false; break }
            f["dueDay"] = .string(next)
        }
        u.ev = .object(f)
        if !u.done && u.reminderEnabled, let date = reminderDate(dueDay: f["dueDay"]?.stringValue ?? "", remindDays: Int(int(f["remindDays"]))) { u.reminderDate = date }
    }
    static func settle(_ payment: Record, records: [Record], period: String, today: String) -> (expense: Record?, updated: Record) {
        var u = payment; var f = u.evFields
        let dueMonth = String(str(payment, "dueDay").prefix(7))
        if str(payment, "startMonth").isEmpty { f["startMonth"] = .string(period < dueMonth ? period : dueMonth) }
        f["skipMonths"] = .array(skipMonths(payment).filter { $0 != period }.map { .string($0) })
        f["lastPaidDay"] = .string(today); u.ev = .object(f)
        advance(&u, past: period)
        if !linkedExpenses(records, paymentID: payment.id, month: period).isEmpty { return (nil, u) }
        var day = occurrenceDay(payment, month: period); if period == String(today.prefix(7)) && day > today { day = today }
        var e = Record(); e.workspace = .home; e.kind = .note; e.title = payment.title; e.notes = payment.notes
        e.ev = .object(["entity": .string("homeFinance"), "financeKind": .string("expense"), "financeDay": .string(day), "amountCents": .integer(int(payment.evFields["amountCents"])), "datePrecision": .string("day"), "financeCategory": .string(payment.evFields["financeCategory"]?.stringValue ?? "Pozostałe"), "paymentID": .string(payment.id.uuidString), "paymentPeriod": .string(period)])
        return (e, u)
    }
    /// „Usuń z miesiąca” / „Pomiń w tym miesiącu”: miesiąc pominięty, wpisy z tego miesiąca do usunięcia.
    static func skip(_ payment: Record, records: [Record], month: String) -> (updated: Record, remove: [Record]) {
        var u = payment; var f = u.evFields
        f["startMonth"] = .string(startMonth(payment))
        f["skipMonths"] = .array(Array(Set(skipMonths(payment) + [month])).sorted().map { .string($0) })
        u.ev = .object(f)
        if String(str(payment, "dueDay").prefix(7)) == month { advance(&u, past: month) }
        return (u, linkedExpenses(records, paymentID: payment.id, month: month))
    }
    static func unskip(_ payment: Record, month: String) -> Record {
        var u = payment; var f = u.evFields; f["skipMonths"] = .array(skipMonths(payment).filter { $0 != month }.map { .string($0) }); u.ev = .object(f); return u
    }
    struct PlanItem: Identifiable { let record: Record; let state: String; let day: String; let expense: Record?; var id: UUID { record.id } }
    static func monthPlan(_ records: [Record], month: String) -> [PlanItem] {
        records.filter { isPayment($0) && occurs($0, in: month) }.map { r -> PlanItem in
            let linked = linkedExpenses(records, paymentID: r.id, month: month)
            let state = !linked.isEmpty ? "added" : (skipMonths(r).contains(month) || r.done) ? "skipped" : "pending"
            return PlanItem(record: r, state: state, day: linked.first.map { str($0, "financeDay") } ?? occurrenceDay(r, month: month), expense: linked.first)
        }.sorted { $0.day != $1.day ? $0.day < $1.day : $0.record.title.localizedCompare($1.record.title) == .orderedAscending }
    }
    struct DuplicateGroup: Identifiable { let keep: Record; let extra: [Record]; var id: UUID { keep.id } }
    static func duplicates(_ records: [Record]) -> [DuplicateGroup] {
        var order: [String] = []; var groups: [String: [Record]] = [:]
        for r in records where r.evFields["entity"]?.stringValue == "homeFinance" && r.evFields["financeKind"]?.stringValue == "expense" {
            let pid = str(r, "paymentID").uppercased()
            let key = pid.isEmpty
                ? "m|" + r.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() + "|" + str(r, "financeDay") + "|" + String(int(r.evFields["amountCents"])) + "|" + str(r, "financeCategory")
                : pid + "|" + (str(r, "paymentPeriod").isEmpty ? String(str(r, "financeDay").prefix(7)) : str(r, "paymentPeriod"))
            if groups[key] == nil { order.append(key) }; groups[key, default: []].append(r)
        }
        return order.compactMap { k in let g = groups[k] ?? []; return g.count > 1 ? DuplicateGroup(keep: g[0], extra: Array(g.dropFirst())) : nil }
    }
    /// Stały wydatek (bez przypomnienia) z istniejącego wydatku: od miesiąca wpisu, kolejny termin w następnym okresie.
    static func templateFrom(_ expense: Record, repeat rep: String) -> Record {
        let day = str(expense, "financeDay"); let anchor = parts(day)?.2 ?? 1
        var t = Record(); t.workspace = .home; t.kind = .note; t.title = expense.title; t.reminderEnabled = false
        t.ev = .object(["entity": .string("homePayment"), "amountCents": .integer(int(expense.evFields["amountCents"])), "dueDay": .string(nextDue(day, repeat: rep, anchor: anchor) ?? day), "anchorDay": .integer(Int64(anchor)), "repeat": .string(rep), "remindDays": .integer(0), "financeCategory": .string(expense.evFields["financeCategory"]?.stringValue ?? "Pozostałe"), "startMonth": .string(String(day.prefix(7)))])
        return t
    }
}
