import Foundation

/// Dom → Jadłospis i lista zakupów. Ten sam format zapisu co Windows (src/meal-plan.js):
/// plan: Dom/Notatka, id 4D45414C-0000-4000-8000-0000RRRRMMDD, ev {entity: homeMealPlan, week, people, slots}
/// pozycja listy: Dom/Notatka, ev {entity: homeShopping, quantity, category, unit?, mealWeek?}, kupione = done.
enum MealPlan {
    static let meals: [(String, String)] = [("breakfast", "Śniadanie"), ("lunch", "Obiad"), ("dinner", "Kolacja")]
    static let days = ["Poniedziałek", "Wtorek", "Środa", "Czwartek", "Piątek"]
    static let shopCategories = ["Warzywa i owoce", "Pieczywo", "Nabiał", "Mięso i ryby", "Suche produkty", "Mrożonki i gotowe", "Inne"]
    static func dish(_ id: String?) -> MealDish? { MealCatalog.dishes.first { $0.id == id } }
    static var calendar: Calendar { var c = Calendar(identifier: .gregorian); c.locale = Locale(identifier: "pl_PL"); c.timeZone = .current; return c }

    static func iso(_ date: Date) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
    static func date(_ day: String) -> Date? {
        let p = day.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3, let d = calendar.date(from: DateComponents(year: p[0], month: p[1], day: p[2], hour: 12)), iso(d) == day else { return nil }
        return d
    }
    static func weekStart(_ date: Date = Date()) -> String {
        let noon = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: date) ?? date
        let weekday = calendar.component(.weekday, from: noon) // 1 = niedziela
        let shift = (weekday + 5) % 7
        return iso(calendar.date(byAdding: .day, value: -shift, to: noon) ?? noon)
    }
    static func addWeeks(_ week: String, _ count: Int) -> String {
        guard let d = date(week), let next = calendar.date(byAdding: .day, value: 7 * count, to: d) else { return week }
        return iso(next)
    }
    static func dayDate(_ week: String, _ index: Int) -> Date { calendar.date(byAdding: .day, value: index, to: date(week) ?? Date()) ?? Date() }
    static func planID(_ week: String) -> UUID? { UUID(uuidString: "4D45414C-0000-4000-8000-0000" + week.replacingOccurrences(of: "-", with: "")) }
    static func slot(_ day: Int, _ meal: String) -> String { "\(day)-\(meal)" }

    static func propose<G: RandomNumberGenerator>(using generator: inout G) -> [String: String] {
        var slots: [String: String] = [:]
        for (meal, _) in meals {
            let pool = MealCatalog.dishes.filter { $0.meal == meal }.shuffled(using: &generator)
            for day in days.indices { slots[slot(day, meal)] = pool[day % pool.count].id }
        }
        return slots
    }
    static func propose() -> [String: String] { var g = SystemRandomNumberGenerator(); return propose(using: &g) }

    /// Do trzech zamienników tego samego posiłku, najpierw spoza bieżącego tygodnia.
    static func substitutes<G: RandomNumberGenerator>(_ slots: [String: String], key: String, using generator: inout G) -> [String] {
        let meal = String(key.split(separator: "-").last ?? "")
        let used = Set(slots.filter { $0.key.hasSuffix("-" + meal) }.map(\.value))
        let all = MealCatalog.dishes.filter { $0.meal == meal }
        var pool = all.filter { !used.contains($0.id) }
        if pool.count < 3 { pool += all.filter { $0.id != slots[key] && !pool.contains($0) } }
        return Array(pool.shuffled(using: &generator).prefix(3)).map(\.id)
    }
    static func substitutes(_ slots: [String: String], key: String) -> [String] { var g = SystemRandomNumberGenerator(); return substitutes(slots, key: key, using: &g) }

    static func quantityText(_ amount: Double, unit: String) -> String {
        func pl(_ v: Double) -> String {
            let text = v.rounded() == v ? String(Int(v)) : String(format: "%.1f", v)
            return text.replacingOccurrences(of: ".", with: ",")
        }
        if unit == "g" || unit == "ml" {
            let step = amount >= 500 ? 50.0 : 10.0
            let v = (amount / step).rounded(.up) * step
            if v >= 1000 { return pl((v / 100).rounded() / 10) + (unit == "g" ? " kg" : " l") }
            return pl(v) + " " + unit
        }
        return pl((amount * 2 - 1e-9).rounded(.up) / 2) + " " + unit
    }
    struct ShopNeed: Equatable { let name: String; let unit: String; let category: String; let amount: Double; var quantity: String { MealPlan.quantityText(amount, unit: unit) } }
    static func shopping(_ slots: [String: String], people: Int) -> [ShopNeed] {
        var totals: [String: ShopNeed] = [:], order: [String] = []
        for id in slots.values { guard let d = dish(id) else { continue }
            for i in d.ingredients {
                let key = i.name.lowercased() + "|" + i.unit
                if let t = totals[key] { totals[key] = ShopNeed(name: t.name, unit: t.unit, category: t.category, amount: t.amount + i.amount * Double(people)) }
                else { totals[key] = ShopNeed(name: i.name, unit: i.unit, category: i.category, amount: i.amount * Double(people)); order.append(key) }
            }
        }
        return order.compactMap { totals[$0] }.sorted { (shopCategories.firstIndex(of: $0.category) ?? 99, $0.name) < (shopCategories.firstIndex(of: $1.category) ?? 99, $1.name) }
    }

    // MARK: Zapis w rekordach
    static func isPlan(_ r: Record) -> Bool { r.workspace == .home && r.evFields["entity"]?.stringValue == "homeMealPlan" }
    static func isItem(_ r: Record) -> Bool { r.workspace == .home && r.evFields["entity"]?.stringValue == "homeShopping" }
    static func people(_ r: Record) -> Int { Int(r.evFields["people"]?.integerValue ?? r.evFields["people"]?.numberAsInt ?? 4) }
    static func slots(_ r: Record) -> [String: String] {
        guard case .object(let map)? = r.evFields["slots"] else { return [:] }
        return map.compactMapValues(\.stringValue).filter { key, _ in key.range(of: #"^[0-4]-(breakfast|lunch|dinner)$"#, options: .regularExpression) != nil }
    }
    static func planRecord(week: String, people: Int, slots: [String: String], existing: Record?) -> Record? {
        guard let id = planID(week), (1...12).contains(people) else { return nil }
        var r = existing ?? Record()
        r.id = id; r.workspace = .home; r.kind = .note
        r.title = "Jadłospis od " + dayDate(week, 0).formatted(.dateTime.day(.twoDigits).month(.twoDigits).year().locale(Locale(identifier: "pl_PL")))
        var fields = r.evFields
        fields["entity"] = .string("homeMealPlan"); fields["week"] = .string(week); fields["people"] = .integer(Int64(people))
        fields["slots"] = .object(slots.mapValues { .string($0) })
        r.ev = .object(fields)
        r.notes = planText(week: week, people: people, slots: slots)
        return r
    }
    static func itemRecord(name: String, quantity: String, category: String, unit: String? = nil, mealWeek: String? = nil) -> Record {
        var r = Record(); r.workspace = .home; r.kind = .note
        r.title = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80)); r.notes = String(quantity.prefix(60))
        var fields: [String: EVJSONValue] = ["entity": .string("homeShopping"), "quantity": .string(String(quantity.prefix(60))), "category": .string(shopCategories.contains(category) ? category : "Inne")]
        if let unit { fields["unit"] = .string(unit) }
        if let mealWeek { fields["mealWeek"] = .string(mealWeek) }
        r.ev = .object(fields)
        return r
    }
    static func planText(week: String, people: Int, slots: [String: String]) -> String {
        let df = DateFormatter(); df.locale = Locale(identifier: "pl_PL"); df.dateFormat = "d.MM.yyyy"
        let short = DateFormatter(); short.locale = Locale(identifier: "pl_PL"); short.dateFormat = "d.MM"
        var lines = ["Jadłospis — tydzień od \(df.string(from: dayDate(week, 0))) (\(people) os.)"]
        for (index, name) in days.enumerated() {
            lines.append("\n\(name) \(short.string(from: dayDate(week, index)))")
            for (meal, label) in meals { lines.append("\(label): \(dish(slots[slot(index, meal)])?.name ?? "—")") }
        }
        return lines.joined(separator: "\n")
    }
    static func shoppingText(_ items: [Record]) -> String {
        let open = items.filter { !$0.done }
        guard !open.isEmpty else { return "Lista zakupów jest pusta." }
        let groups = Dictionary(grouping: open) { $0.evFields["category"]?.stringValue ?? "Inne" }
        let ordered = groups.keys.sorted { (shopCategories.firstIndex(of: $0) ?? 99) < (shopCategories.firstIndex(of: $1) ?? 99) }
        return "Lista zakupów — EV app\n" + ordered.map { category in
            "\n\(category):\n" + (groups[category] ?? []).sorted { $0.title < $1.title }.map { r in
                let q = r.evFields["quantity"]?.stringValue ?? ""; return "☐ " + r.title + (q.isEmpty ? "" : " — " + q)
            }.joined(separator: "\n")
        }.joined(separator: "\n")
    }
}

/// Deterministyczny generator do testów (te same wyniki przy tym samym ziarnie).
struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed &+ 0x9E3779B97F4A7C15 }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}
