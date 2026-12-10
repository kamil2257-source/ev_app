import SwiftUI
import Charts

/// Finanse 3.3 (iPhone) — ten sam układ co w Windows: miesiąc w skrócie z budżetem, zaległe płatności,
/// stałe opłaty do odhaczenia, wpisy dzień po dniu, „Na co idą pieniądze” i ostatnie 6 miesięcy.
enum FinanceStyle {
    static let income = Color(red: 31/255, green: 150/255, blue: 98/255)
    static func symbol(_ category: String) -> String {
        switch category {
        case "Wynagrodzenie": return "banknote"
        case "Praca dodatkowa": return "briefcase"
        case "Sprzedaż": return "cart"
        case "Premie i prezenty": return "gift"
        case "Zwroty": return "arrow.uturn.backward.circle"
        case "Dom i rachunki": return "house"
        case "Transport": return "fuelpump"
        case "Raty i zobowiązania": return "creditcard"
        case "Abonamenty": return "repeat.circle"
        case "Rodzina": return "person.2"
        case "Zdrowie": return "cross.case"
        case "Podróże": return "airplane"
        default: return "ellipsis.circle"
        }
    }
    static func icon(_ category: String) -> some View {
        Image(systemName: symbol(category)).font(.system(size: 16, weight: .semibold)).foregroundStyle(Workspace.home.readableAccent)
            .frame(width: 36, height: 36).background(Circle().fill(Workspace.home.color.opacity(0.16))).accessibilityHidden(true)
    }
    static func dayMonth(_ day: String) -> String { day.split(separator: "-").reversed().prefix(2).joined(separator: ".") }
    static func monthName(_ day: String) -> String {
        let p = day.split(separator: "-").compactMap { Int($0) }
        guard p.count >= 2, let d = Calendar.current.date(from: DateComponents(year: p[0], month: p[1], day: 1)) else { return day }
        let f = DateFormatter(); f.locale = Locale(identifier: "pl_PL"); f.dateFormat = "LLLL"; return f.string(from: d)
    }
    static func entries(_ n: Int) -> String { "\(n) " + (n == 1 ? "wpis" : (2...4).contains(n % 10) && !(12...14).contains(n % 100) ? "wpisy" : "wpisów") }
}

/// Miesiąc w skrócie: Wpływy / Wydatki / Zostaje i pasek budżetu z kwotą na dzień.
struct FinanceSummarySection: View {
    @EnvironmentObject private var store: Store
    let month: String
    let inflow: Int64, expense: Int64, inCount: Int, outCount: Int
    @State private var editingBudget = false
    private var daysLeft: Int? {
        let today = HomeFinance.day(Date()), cur = String(today.prefix(7))
        guard month == cur, let range = Calendar.current.range(of: .day, in: .month, for: Date()) else { return nil }
        return range.count - Calendar.current.component(.day, from: Date()) + 1
    }
    var body: some View {
        let s = FinancePlan.budgetStatus(store.records, month: month), net = inflow - expense
        Section {
            HStack(alignment: .top, spacing: 0) {
                figure("Wpływy", HomeFinance.money(inflow), FinanceStyle.entries(inCount), FinanceStyle.income)
                Divider()
                figure("Wydatki", HomeFinance.money(expense), FinanceStyle.entries(outCount), .primary)
                Divider()
                figure(net >= 0 ? "Zostaje" : "Brakuje", HomeFinance.money(abs(net)), "wpływy − wydatki", net >= 0 ? Workspace.home.readableAccent : .red)
            }.padding(.vertical, 6)
            if s.limit == 0 {
                HStack {
                    Text("Ustaw limit wydatków, a aplikacja ostrzeże Cię, zanim go przekroczysz.").font(BrandFont.footnote).foregroundStyle(.secondary)
                    Spacer()
                    Button("Ustaw budżet") { editingBudget = true }.buttonStyle(.bordered).accessibilityIdentifier("budget-edit")
                }
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Budżet").font(BrandFont.headline)
                        Text(message(s)).font(BrandFont.subheadline.weight(.semibold)).foregroundStyle(s.level == .over ? .red : s.level == .warn ? .orange : .primary)
                            .accessibilityIdentifier("budget-message")
                        Spacer()
                        Button("Zmień") { editingBudget = true }.buttonStyle(.borderless).accessibilityIdentifier("budget-edit")
                    }
                    ProgressView(value: Double(min(s.spent, s.limit)), total: Double(max(s.limit, 1))).tint(s.level == .over ? .red : s.level == .warn ? .orange : Workspace.home.color)
                    if let left = daysLeft, s.left > 0 {
                        Text("Do końca miesiąca \(left) \(left == 1 ? "dzień" : "dni") — to ok. \(HomeFinance.money(s.left / Int64(left))) dziennie.").font(BrandFont.caption).foregroundStyle(.secondary)
                    }
                }.padding(.vertical, 4)
            }
        }
        .sheet(isPresented: $editingBudget) { BudgetEditor() }
    }
    private func figure(_ label: String, _ value: String, _ sub: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(BrandFont.caption.weight(.semibold)).foregroundStyle(.secondary)
            Text(value).font(BrandFont.number(19, .bold)).foregroundStyle(color).minimumScaleFactor(0.6).lineLimit(1)
            Text(sub).font(BrandFont.caption2).foregroundStyle(.secondary).lineLimit(1)
        }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 6)
            .accessibilityElement(children: .combine)
    }
    private func message(_ s: FinancePlan.BudgetStatus) -> String {
        s.level == .over ? "przekroczony o " + HomeFinance.money(-s.left) : "zostało " + HomeFinance.money(s.left) + " z " + HomeFinance.money(s.limit) + (s.level == .warn ? " (\(s.percent)%)" : "")
    }
}

/// Płatności z przypomnieniem, których termin minął w poprzednich miesiącach — „Zapłacone” rozlicza najstarszy.
struct FinanceOverdueSection: View {
    @EnvironmentObject private var store: Store
    @State private var notice: String?
    private var overdue: [Record] {
        let cur = String(HomeFinance.day(Date()).prefix(7))
        return store.records.filter { FinancePlan.isPayment($0) && !$0.done && $0.reminderEnabled && String(FinancePlan.str($0, "dueDay").prefix(7)) < cur }
            .sorted { FinancePlan.str($0, "dueDay") < FinancePlan.str($1, "dueDay") }
    }
    var body: some View {
        if !overdue.isEmpty {
            Section {
                ForEach(overdue) { p in
                    let due = FinancePlan.str(p, "dueDay")
                    HStack(spacing: 10) {
                        Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.red).font(.system(size: 20))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(p.title).font(BrandFont.headline)
                            Text("Termin minął " + due.split(separator: "-").reversed().joined(separator: ".")).font(BrandFont.caption.bold()).foregroundStyle(.red)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                        VStack(alignment: .trailing, spacing: 4) {
                            Text(HomeFinance.money(FinancePlan.int(p.evFields["amountCents"]))).font(BrandFont.headline).monospacedDigit()
                            Button("Zapłacone za " + FinanceStyle.monthName(due)) { pay(p) }
                                .buttonStyle(.borderedProminent).controlSize(.small).accessibilityIdentifier("payment-pay")
                        }
                    }.padding(.vertical, 2)
                }
            } header: { Text("Zaległe płatności").foregroundStyle(.red) }
            .alert("Płatność", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) { Button("OK") { notice = nil } } message: { Text(notice ?? "") }
        }
    }
    private func pay(_ p: Record) {
        let today = HomeFinance.day(Date()), due = FinancePlan.str(p, "dueDay")
        let result = FinancePlan.pay(p, records: store.records, today: today), period = FinanceMonth.label(String(due.prefix(7)))
        if (result.expense.map { store.save($0) } ?? true) && store.saveEdited(result.updated, original: p) {
            notice = (result.expense != nil ? "Zapisano " + HomeFinance.money(FinancePlan.int(p.evFields["amountCents"])) + " za " + period : "Wydatek za " + period + " był już zapisany") + "."
            store.scheduleNotifications()
        }
    }
}

/// Na co idą pieniądze — kategorie z limitem z budżetu, jeśli jest ustawiony.
struct FinanceCategoriesSection: View {
    @EnvironmentObject private var store: Store
    let entries: [Record]
    var body: some View {
        let limits = Dictionary(uniqueKeysWithValues: FinancePlan.budgetStatus(store.records, month: "0000-00").categories.map { ($0.name, $0.limit) })
        var values: [String: Int64] = [:]
        for r in entries where r.evFields["financeKind"]?.stringValue == "expense" { values[r.evFields["financeCategory"]?.stringValue ?? "Pozostałe", default: 0] += r.evFields["amountCents"]?.integerValue ?? 0 }
        let groups = values.sorted { $0.value > $1.value }, total = max(1, values.values.reduce(0, +))
        return Section("Na co idą pieniądze") {
            if groups.isEmpty { Text("Brak wydatków w tym miesiącu.").foregroundStyle(.secondary) }
            ForEach(groups, id: \.key) { group in
                let name = group.key, amount = group.value
                let limit = limits[name] ?? 0, over = limit > 0 && amount > limit
                HStack(alignment: .top, spacing: 12) {
                    FinanceStyle.icon(name)
                    VStack(alignment: .leading, spacing: 5) {
                        HStack { Text(name).font(BrandFont.subheadline.bold()); Spacer(); Text(HomeFinance.money(amount)).font(BrandFont.subheadline.bold()).monospacedDigit() }
                        ProgressView(value: Double(min(amount, limit > 0 ? limit : total)), total: Double(limit > 0 ? limit : total))
                            .tint(over ? .red : limit > 0 && Double(amount) >= Double(limit) * 0.8 ? .orange : Workspace.home.color)
                        Text(limit > 0 ? (over ? "Limit \(HomeFinance.money(limit)) przekroczony o \(HomeFinance.money(amount - limit))" : "Limit \(HomeFinance.money(limit)) · zostało \(HomeFinance.money(limit - amount))") : "\(Int((Double(amount) / Double(total) * 100).rounded()))% wydatków")
                            .font(BrandFont.caption).foregroundStyle(over ? .red : .secondary)
                    }
                }.padding(.vertical, 3)
            }
        }
    }
}

/// Ostatnie 6 miesięcy kończące się na oglądanym; dotknięcie słupka otwiera miesiąc.
struct FinanceRecentChart: View {
    let records: [Record]; let month: String
    let open: (String) -> Void
    struct Point: Identifiable { let id: String; let month: String; let label: String; let kind: String; let amount: Double }
    private var months: [String] {
        let p = month.split(separator: "-").compactMap { Int($0) }
        guard p.count == 2 else { return [month] }
        return (0..<6).map { i in let idx = p[0] * 12 + p[1] - 1 - 5 + i; return String(format: "%04d-%02d", idx / 12, idx % 12 + 1) }
    }
    private var points: [Point] {
        months.flatMap { m in
            let rows = records.filter { ($0.evFields["financeDay"]?.stringValue ?? "").hasPrefix(m + "-") }
            let label = String(FinanceStyle.monthName(m + "-01").prefix(3))
            return ["Wpływy", "Wydatki"].map { kind in
                let amount = rows.filter { ($0.evFields["financeKind"]?.stringValue == "expense") == (kind == "Wydatki") }.reduce(Int64(0)) { $0 + ($1.evFields["amountCents"]?.integerValue ?? 0) }
                return Point(id: m + kind, month: m, label: label, kind: kind, amount: Double(amount) / 100)
            }
        }
    }
    var body: some View {
        Section("Ostatnie 6 miesięcy") {
            Chart(points) { p in
                BarMark(x: .value("Miesiąc", p.label), y: .value("PLN", p.amount)).foregroundStyle(by: .value("Rodzaj", p.kind)).position(by: .value("Rodzaj", p.kind))
                    .opacity(p.month == month ? 1 : 0.55)
            }
            .chartForegroundStyleScale(["Wpływy": Workspace.home.color, "Wydatki": Color.orange]).frame(height: 170)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    ForEach(months, id: \.self) { m in
                        Button(FinanceStyle.monthName(m + "-01").capitalized) { open(m) }
                            .buttonStyle(.bordered).controlSize(.small).tint(m == month ? Workspace.home.color : .secondary)
                    }
                }
            }
        }
    }
}
