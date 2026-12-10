import SwiftUI
import Charts

/// Pulpit 3.1 (projekt „Dashboard”): kafelki z liczbami, wykres tygodniowy, zadania według statusu.
/// Ten sam układ i te same wyliczenia co Windows 3.1.
struct DashboardPanels: View {
    @EnvironmentObject private var store: Store
    let workspace: Workspace
    private var accent: Color { workspace == .home ? Workspace.home.color : Workspace.work.color }
    private var live: Color { workspace == .home ? Color(red: 0.53, green: 0.66, blue: 0.94) : Color(red: 0.37, green: 0.83, blue: 0.61) }
    private var actions: [Record] { store.list(workspace).filter(\.isAction) }
    private var open: [Record] { actions.filter { !$0.done } }

    struct Kpi: Identifiable { let id = UUID(); let label: String; let value: String; let unit: String; let sub: String; let color: Color }
    struct Week: Identifiable { let id = UUID(); let label: String; let value: Double; let current: Bool }
    struct Slice: Identifiable { let id: String; let label: String; let count: Int; let color: Color }

    static func plural(_ n: Int, _ one: String, _ few: String, _ many: String) -> String {
        n == 1 ? one : ((2...4).contains(n % 10) && !(12...14).contains(n % 100) ? few : many)
    }
    private func status(_ r: Record) -> String {
        if r.done { return "done" }
        let s = r.evFields["taskStatus"]?.stringValue ?? "open"
        return ["progress", "blocked"].contains(s) ? s : "open"
    }
    private var kpis: [Kpi] {
        let today = Calendar.current.startOfDay(for: Date()), tomorrow = today.addingTimeInterval(86400)
        let late = open.filter { $0.hasDate && $0.date < today }.count, now = open.filter { $0.hasDate && $0.date >= today && $0.date < tomorrow }.count
        var list = [Kpi(label: "Otwarte zadania", value: "\(open.count)", unit: "", sub: "\(late) po terminie, \(now) na dziś", color: late > 0 ? .red : .secondary)]
        if workspace == .work {
            let cal = WorkHours.calendar, comps = Calendar.current.dateComponents([.year, .month], from: Date())
            let y = comps.year!, m = comps.month!, count = WorkHours.count(year: y, month: m)
            let minutes = (1...count).compactMap { WorkHours.records(store.records, day: WorkHours.key(year: y, month: m, day: $0)).first?.workHours?.minutes }.reduce(0, +)
            let workdays = (1...count).filter { d in let w = cal.component(.weekday, from: WorkHours.date(WorkHours.key(year: y, month: m, day: d))!); return w != 1 && w != 7 }.count
            let norm = workdays * 8 * 60
            list.append(Kpi(label: "Godziny w miesiącu", value: WorkHours.format(minutes), unit: "h", sub: norm > 0 ? "\(Int((Double(minutes) / Double(norm) * 100).rounded()))% normy \(WorkHours.format(norm)) h" : "", color: .secondary))
            let issues = store.list(.work, .issue).filter { !$0.done }
            list.append(Kpi(label: "Awarie i usterki", value: "\(issues.count)", unit: "", sub: issues.first?.title ?? "brak zgłoszeń", color: .secondary))
            let est = store.list(.work, .estimate).filter { !$0.done }
            let sum = est.reduce(0.0) { $0 + $1.costs.reduce(0.0) { $0 + $1.quantity * $1.price } * (1 + $1.vat / 100) }
            list.append(Kpi(label: "Wyceny w toku", value: sum.formatted(.number.precision(.fractionLength(0)).locale(Locale(identifier: "pl_PL"))), unit: "zł", sub: "\(est.count) " + Self.plural(est.count, "wycena", "wyceny", "wycen"), color: .secondary))
        } else {
            let month = String(ISO8601DateFormatter.string(from: Date(), timeZone: .current, formatOptions: [.withFullDate]).prefix(7))
            let budget = FinancePlan.budgetStatus(store.records, month: month)
            list.append(Kpi(label: "Budżet miesiąca", value: (Double(budget.spent) / 100).formatted(.number.precision(.fractionLength(0)).locale(Locale(identifier: "pl_PL"))), unit: "zł", sub: budget.limit > 0 ? "\(budget.percent)% z \(budget.limit / 100) zł" : "limit nie jest ustawiony", color: budget.level == .over ? .red : .secondary))
            let shop = store.records.filter { $0.workspace == .home && $0.evFields["entity"]?.stringValue == "homeShopping" }
            list.append(Kpi(label: "Lista zakupów", value: "\(shop.filter { !$0.done }.count)", unit: "", sub: "\(shop.filter(\.done).count) kupionych", color: .secondary))
            let pays = store.records.filter(FinancePlan.isPayment)
            list.append(Kpi(label: "Stałe płatności", value: "\(pays.count)", unit: "", sub: "przypomnienia w Finansach", color: .secondary))
        }
        return list
    }
    private var weeks: [Week] {
        var cal = Calendar(identifier: .iso8601); cal.timeZone = .current
        let monday = cal.dateInterval(of: .weekOfYear, for: Date())!.start
        let entries = store.records.compactMap { r -> (Date, Int)? in guard r.workspace == .work, let h = r.workHours, let d = WorkHours.date(h.day) else { return nil }; return (d, h.minutes) }
        return (0..<12).reversed().map { k in
            let start = cal.date(byAdding: .weekOfYear, value: -k, to: monday)!, end = cal.date(byAdding: .day, value: 7, to: start)!
            let minutes = entries.filter { $0.0 >= start.addingTimeInterval(-43200) && $0.0 < end.addingTimeInterval(-43200) }.reduce(0) { $0 + $1.1 }
            return Week(label: "\(cal.component(.weekOfYear, from: start))", value: Double(minutes) / 60, current: k == 0)
        }
    }
    private var slices: [Slice] {
        [("open", "Do zrobienia", Workspace.home.color), ("progress", "W toku", Color(red: 0.85, green: 0.58, blue: 0.17)), ("blocked", "Zablokowane", Color(red: 0.90, green: 0.41, blue: 0.48)), ("done", "Wykonane", Color(red: 0.25, green: 0.69, blue: 0.49))]
            .map { key, label, color in Slice(id: key, label: label, count: actions.filter { status($0) == key }.count, color: color) }
    }

    var body: some View {
        VStack(spacing: 12) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(kpis) { k in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(k.label).font(BrandFont.caption).foregroundStyle(.secondary).lineLimit(1)
                        HStack(alignment: .firstTextBaseline, spacing: 2) {
                            Text(k.value).font(BrandFont.number(26)).minimumScaleFactor(0.6).lineLimit(1)
                            if !k.unit.isEmpty { Text(k.unit).font(BrandFont.subheadline).foregroundStyle(.secondary) }
                        }
                        Text(k.sub).font(BrandFont.caption2).foregroundStyle(k.color).lineLimit(2)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(12)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Color(.secondarySystemGroupedBackground)))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.primary.opacity(0.08)))
                    .accessibilityElement(children: .combine)
                }
            }
            if workspace == .work {
                let data = weeks
                VStack(alignment: .leading, spacing: 8) {
                    HStack { Text("Godziny pracy").font(BrandFont.headline); Spacer(); Text("12 tygodni").font(BrandFont.caption).foregroundStyle(.secondary) }
                    if data.allSatisfy({ $0.value == 0 }) {
                        Text("Brak wpisów godzin w ostatnich 12 tygodniach.").font(BrandFont.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 90)
                    } else {
                        Chart {
                            ForEach(data) { w in
                                BarMark(x: .value("Tydzień", w.label), y: .value("Godziny", w.value))
                                    .foregroundStyle(w.current ? live : Color(red: 0.14, green: 0.26, blue: 0.37))
                                    .cornerRadius(3)
                            }
                            RuleMark(y: .value("Etat", 40)).lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4])).foregroundStyle(.secondary)
                                .annotation(position: .top, alignment: .trailing) { Text("etat 40 h").font(BrandFont.caption2).foregroundStyle(.secondary) }
                        }
                        .chartYAxis { AxisMarks(position: .leading) { v in AxisGridLine(); AxisValueLabel { if let n = v.as(Double.self) { Text("\(Int(n)) h") } } } }
                        .frame(height: 150)
                        .accessibilityLabel("Godziny pracy w ostatnich 12 tygodniach")
                    }
                }
                .padding(14).background(RoundedRectangle(cornerRadius: 14).fill(Color(.secondarySystemGroupedBackground)))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.primary.opacity(0.08)))
            }
            let parts = slices
            let total = parts.reduce(0) { $0 + $1.count }
            HStack(spacing: 16) {
                ZStack {
                    if total == 0 { Circle().stroke(Color.secondary.opacity(0.25), lineWidth: 14) }
                    else {
                        Chart(parts.filter { $0.count > 0 }) { s in SectorMark(angle: .value("Liczba", s.count), innerRadius: .ratio(0.72), angularInset: 1.5).foregroundStyle(s.color) }
                            .chartLegend(.hidden)
                    }
                    VStack(spacing: 0) { Text("\(total)").font(BrandFont.number(22)); Text(Self.plural(total, "zadanie", "zadania", "zadań")).font(BrandFont.caption2).foregroundStyle(.secondary) }
                }.frame(width: 104, height: 104)
                VStack(spacing: 6) {
                    ForEach(parts) { s in
                        HStack { RoundedRectangle(cornerRadius: 2).fill(s.color).frame(width: 9, height: 9); Text(s.label).font(BrandFont.subheadline); Spacer(); Text("\(s.count)").font(BrandFont.subheadline.bold()).monospacedDigit() }
                    }
                }
            }
            .padding(14).background(RoundedRectangle(cornerRadius: 14).fill(Color(.secondarySystemGroupedBackground)))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.primary.opacity(0.08)))
            .accessibilityElement(children: .combine).accessibilityLabel("Zadania według statusu")
        }
        .accessibilityIdentifier("dashboard-hero")
    }
}
