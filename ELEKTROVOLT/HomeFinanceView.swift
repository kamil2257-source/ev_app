import SwiftUI
import Charts
import UniformTypeIdentifiers

enum HomeFinance {
    static let categories = ["Wynagrodzenie", "Praca dodatkowa", "Sprzedaż", "Premie i prezenty", "Zwroty", "Dom i rachunki", "Transport", "Raty i zobowiązania", "Abonamenty", "Rodzina", "Zdrowie", "Podróże", "Pozostałe"]
    static let kinds = ["salary": "Wypłata", "income": "Inny przychód", "expense": "Wydatek"]
    static func cents(_ text: String) -> Int64? {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
        guard value.range(of: #"^\d{1,10}(\.\d{1,2})?$"#, options: .regularExpression) != nil else { return nil }
        let parts = value.split(separator: ".")
        guard let whole = Int64(parts[0]) else { return nil }
        let fractional = parts.count == 2 ? String(parts[1]) : ""
        let amount = whole * 100 + (Int64(fractional.padding(toLength: 2, withPad: "0", startingAt: 0)) ?? 0)
        return amount > 0 ? amount : nil
    }
    static func day(_ date: Date) -> String {
        let f = DateFormatter(); f.calendar = Calendar(identifier: .gregorian); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"; return f.string(from: date)
    }
    static func date(_ day: String) -> Date? {
        let f = DateFormatter(); f.calendar = Calendar(identifier: .gregorian); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"; return f.date(from: day)
    }
    static func money(_ cents: Int64) -> String {
        let f = NumberFormatter(); f.numberStyle = .currency; f.currencyCode = "PLN"; f.locale = Locale(identifier: "pl_PL")
        return f.string(from: NSDecimalNumber(value: cents).dividing(by: NSDecimalNumber(value: 100))) ?? "—"
    }
}
struct HomeFinanceView: View {
    @EnvironmentObject private var store: Store
    @State private var month = Date()
    @State private var editing: Record?
    @State private var filter = "all"
    @State private var search = ""
    @State private var category = "all"
    @State private var importing = false
    @State private var pendingData: Data?
    @State private var importSummary = ""
    @State private var confirmImport = false
    @State private var message: String?
    private var prefix: String { String(HomeFinance.day(month).prefix(7)) }
    private var allEntries: [Record] { store.records.filter { $0.workspace == .home && $0.evFields["entity"]?.stringValue == "homeFinance" } }
    private var entries: [Record] { allEntries.filter { ($0.evFields["financeDay"]?.stringValue ?? "").hasPrefix(prefix + "-") } }
    private var visible: [Record] {
        entries.filter { (filter == "all" || (filter == "in" ? $0.evFields["financeKind"]?.stringValue != "expense" : $0.evFields["financeKind"]?.stringValue == filter)) && (category == "all" || ($0.evFields["financeCategory"]?.stringValue ?? "Pozostałe") == category) && (search.isEmpty || ($0.title + " " + $0.notes).localizedCaseInsensitiveContains(search)) }
            .sorted { ($0.evFields["financeDay"]?.stringValue ?? "") > ($1.evFields["financeDay"]?.stringValue ?? "") }
    }
    private func sum(_ kind: String) -> Int64 { entries.filter { $0.evFields["financeKind"]?.stringValue == kind }.reduce(0) { $0 + ($1.evFields["amountCents"]?.integerValue ?? 0) } }
    private var income: Int64 { sum("salary") + sum("income") }
    private func add(_ kind: String) {
        var r = Record(); r.workspace = .home; r.kind = .note; r.title = HomeFinance.kinds[kind]!
        let day = String(HomeFinance.day(Date()).prefix(7)) == prefix ? HomeFinance.day(Date()) : prefix + "-01"
        r.evFields = ["entity": .string("homeFinance"), "financeKind": .string(kind), "financeDay": .string(day)]
        editing = r
    }
    private var expenseGroups: [(name: String, amount: Int64)] {
        var values: [String: Int64] = [:]
        for r in entries where r.evFields["financeKind"]?.stringValue == "expense" { values[r.evFields["financeCategory"]?.stringValue ?? "Pozostałe", default: 0] += r.evFields["amountCents"]?.integerValue ?? 0 }
        return values.map { (name: $0.key, amount: $0.value) }.sorted { $0.amount > $1.amount }
    }
    private var selectedYear: Int { Calendar.current.component(.year, from: month) }
    private var selectedMonth: Int { Calendar.current.component(.month, from: month) }
    private func select(year: Int, number: Int) { month = Calendar.current.date(from: DateComponents(year: year, month: number, day: 1)) ?? month }
    private var years: [Int] { Array(Set(allEntries.compactMap { Int(($0.evFields["financeDay"]?.stringValue ?? "").prefix(4)) } + [selectedYear, Calendar.current.component(.year, from: Date())])).sorted().reversed() }
    private var dayGroups: [(key: String, rows: [Record])] {
        let grouped = Dictionary(grouping: visible) { r in r.evFields["datePrecision"]?.stringValue == "month" ? "month" : (r.evFields["financeDay"]?.stringValue ?? "") }
        return grouped.map { (key: $0.key, rows: $0.value) }.sorted { a, b in a.key == "month" ? false : b.key == "month" ? true : a.key > b.key }
    }
    private func dayTitle(_ key: String) -> String {
        guard key != "month", let date = HomeFinance.date(key) else { return "Bez konkretnego dnia" }
        let f = DateFormatter(); f.locale = Locale(identifier: "pl_PL"); f.dateFormat = "EEEE, d MMMM"
        let text = f.string(from: date)
        if Calendar.current.isDateInToday(date) { f.dateFormat = "d MMMM"; return "Dziś, " + f.string(from: date) }
        if Calendar.current.isDateInYesterday(date) { f.dateFormat = "d MMMM"; return "Wczoraj, " + f.string(from: date) }
        return text.prefix(1).uppercased() + text.dropFirst()
    }
    private var monthTitle: String { let t = FinanceMonth.label(prefix); return t.prefix(1).uppercased() + t.dropFirst() }
    var body: some View {
        List {
            // Miesiąc i dodawanie — na samej górze, jak w Windows.
            Section {
                periodPicker
                HStack(spacing: 10) {
                    Button { add("expense") } label: { Label("Wydatek", systemImage: "plus").frame(maxWidth: .infinity) }
                        .buttonStyle(.borderedProminent).accessibilityIdentifier("finance-add-expense")
                    Button { add("salary") } label: { Label("Wpływ", systemImage: "plus").frame(maxWidth: .infinity) }
                        .buttonStyle(.bordered).accessibilityIdentifier("finance-add-income")
                    Menu {
                        Button { add("income") } label: { Label("Inny przychód", systemImage: "plus.circle") }
                        Button { importing = true } label: { Label("Wczytaj dane finansowe", systemImage: "square.and.arrow.down") }
                    } label: { Image(systemName: "ellipsis.circle").font(.system(size: 22)) }
                        .accessibilityLabel("Więcej").accessibilityIdentifier("finance-import")
                }.controlSize(.large)
            }
            FinanceSummarySection(month: prefix, inflow: income, expense: sum("expense"),
                                  inCount: entries.filter { $0.evFields["financeKind"]?.stringValue != "expense" }.count,
                                  outCount: entries.filter { $0.evFields["financeKind"]?.stringValue == "expense" }.count)
            FinanceOverdueSection()
            FinanceRecurringSection(month: prefix)
            Section {
                Picker("Pokaż", selection: $filter) { Text("Wszystko").tag("all"); Text("Wydatki").tag("expense"); Text("Wpływy").tag("in") }
                    .pickerStyle(.segmented)
                Picker("Kategoria", selection: $category) { Text("Wszystkie").tag("all"); ForEach(HomeFinance.categories, id: \.self) { Text($0).tag($0) } }.pickerStyle(.menu)
                if visible.isEmpty {
                    ContentUnavailableView(entries.isEmpty ? "Brak wpisów w tym miesiącu" : "Brak pasujących wpisów", systemImage: "tray",
                                           description: Text(entries.isEmpty ? "Dodaj wydatek albo wpływ przyciskami u góry." : "Zmień filtr albo wyszukiwane słowo."))
                }
            } header: { HStack { Text("Wpisy"); Spacer(); Text(FinanceStyle.entries(entries.count)) } }
            ForEach(dayGroups, id: \.key) { group in
                let net = group.rows.reduce(Int64(0)) { $0 + ($1.evFields["financeKind"]?.stringValue == "expense" ? -1 : 1) * ($1.evFields["amountCents"]?.integerValue ?? 0) }
                Section {
                    ForEach(group.rows) { r in entryRow(r) }
                        .onDelete { offsets in let selected = offsets.map { group.rows[$0] }; for r in selected { store.delete(r) } }
                } header: {
                    HStack { Text(dayTitle(group.key)); Spacer(); Text((net < 0 ? "−" : "+") + HomeFinance.money(abs(net))).monospacedDigit().foregroundStyle(net < 0 ? Color.secondary : FinanceStyle.income) }
                }
            }
            FinanceCategoriesSection(entries: entries)
            FinanceRecentChart(records: allEntries, month: prefix) { m in
                let p = m.split(separator: "-").compactMap { Int($0) }; if p.count == 2 { select(year: p[0], number: p[1]) }
            }
        }
        .navigationTitle("Finanse")
        .searchable(text: $search, prompt: "Opis lub notatka")
        .sheet(item: $editing) { HomeFinanceEditor(original: $0).environmentObject(store) }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            do {
                let url = try result.get(); let access = url.startAccessingSecurityScopedResource(); defer { if access { url.stopAccessingSecurityScopedResource() } }
                let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                guard size <= 16 * 1024 * 1024 else { throw FinanceImport.Failure.invalid }
                let data = try Data(contentsOf: url), incoming = try FinanceImport.records(data)
                let added = try FinanceImport.additions(incoming, to: store.records)
                let periods = added.compactMap { $0.evFields["financeDay"]?.stringValue }.sorted()
                importSummary = "Nowe wpisy: \(added.count). Już istniejące: \(incoming.count - added.count).\nOkres: \(periods.first.map { String($0.prefix(7)) } ?? "—") – \(periods.last.map { String($0.prefix(7)) } ?? "—").\nWpisy bez dnia pozostaną oznaczone miesiącem."
                pendingData = data; confirmImport = true
            } catch { message = error.localizedDescription }
        }
        .alert("Wczytać dane?", isPresented: $confirmImport) {
            Button("Wczytaj") {
                guard let data = pendingData else { return }
                if let count = store.importFinance(data) {
                    if let latest = try? FinanceImport.records(data).compactMap({ $0.evFields["financeDay"]?.stringValue }).max() {
                        let parts = latest.split(separator: "-").compactMap { Int($0) }; if parts.count == 3 { select(year: parts[0], number: parts[1]) }
                    }
                    message = "Dodano \(count) wpisów. Istniejące dane pozostały zachowane."
                } else { message = store.error ?? "Nie zapisano importu." }
                pendingData = nil
            }
            Button("Anuluj", role: .cancel) { pendingData = nil }
        } message: { Text(importSummary) }
        .alert("Finanse", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) { Button("OK") { message = nil } } message: { Text(message ?? "") }
    }
    private var periodPicker: some View {
        HStack {
            Button { select(year: selectedYear, number: selectedMonth - 1) } label: { Image(systemName: "chevron.left").font(.system(size: 18, weight: .semibold)).frame(width: 40, height: 40) }
                .accessibilityLabel("Poprzedni miesiąc")
            Spacer()
            Menu {
                Picker("Miesiąc", selection: Binding(get: { selectedMonth }, set: { select(year: selectedYear, number: $0) })) {
                    ForEach(1...12, id: \.self) { Text(Calendar.current.monthSymbols[$0 - 1].capitalized).tag($0) }
                }
                Picker("Rok", selection: Binding(get: { selectedYear }, set: { select(year: $0, number: selectedMonth) })) { ForEach(years, id: \.self) { Text(String($0)).tag($0) } }
                if prefix != String(HomeFinance.day(Date()).prefix(7)) { Button("Wróć do bieżącego") { month = Date() } }
            } label: { Text(monthTitle).font(BrandFont.title2.bold()).foregroundStyle(.primary) }
                .accessibilityLabel("Miesiąc: " + monthTitle).accessibilityHint("Wybierz inny miesiąc")
            Spacer()
            Button { select(year: selectedYear, number: selectedMonth + 1) } label: { Image(systemName: "chevron.right").font(.system(size: 18, weight: .semibold)).frame(width: 40, height: 40) }
                .accessibilityLabel("Następny miesiąc")
        }.buttonStyle(.borderless)
    }
    private func summaryRow(_ title: String, value: Int64, icon: String) -> some View {
        HStack { Label(title, systemImage: icon); Spacer(); Text(HomeFinance.money(value)).bold().monospacedDigit() }.font(BrandFont.subheadline)
    }
    private func entryRow(_ r: Record) -> some View {
        Button { editing = r } label: { FinanceEntryLabel(record: r) }
    }
}
private struct FinanceEntryLabel: View {
    let record: Record
    private var kind: String { record.evFields["financeKind"]?.stringValue ?? "expense" }
    private var amount: String { (kind == "expense" ? "−" : "+") + HomeFinance.money(record.evFields["amountCents"]?.integerValue ?? 0) }
    private var category: String { record.evFields["financeCategory"]?.stringValue ?? "Pozostałe" }
    private var detail: String {
        [kind == "expense" ? category : (HomeFinance.kinds[kind] ?? "") + " · " + category,
         record.evFields["paymentID"] != nil ? "stała opłata" : "",
         record.evFields["importSource"] != nil ? "z arkusza" : "",
         record.notes].filter { !$0.isEmpty }.joined(separator: " · ")
    }
    var body: some View {
        HStack(spacing: 12) {
            FinanceStyle.icon(category)
            VStack(alignment: .leading, spacing: 2) {
                Text(record.title).font(BrandFont.headline).foregroundStyle(Color.primary).lineLimit(1)
                Text(detail).font(BrandFont.caption).foregroundStyle(Color.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            Text(amount).font(BrandFont.headline).monospacedDigit().foregroundStyle(kind == "expense" ? Color.primary : FinanceStyle.income).fixedSize()
        }.padding(.vertical, 2).contentShape(Rectangle())
    }
}

private struct FinanceYearChart: View {
    let records: [Record]; let year: Int
    struct Point: Identifiable { let id: String; let month: Int; let kind: String; let amount: Double }
    private var points: [Point] {
        (1...12).flatMap { month in
            let prefix = String(format: "%04d-%02d-", year, month)
            let rows = records.filter { ($0.evFields["financeDay"]?.stringValue ?? "").hasPrefix(prefix) }
            return ["Przychody", "Wydatki"].map { kind in
                let amount = rows.filter { ($0.evFields["financeKind"]?.stringValue == "expense") == (kind == "Wydatki") }.reduce(Int64(0)) { $0 + ($1.evFields["amountCents"]?.integerValue ?? 0) }
                return Point(id: "\(month)-\(kind)", month: month, kind: kind, amount: Double(amount) / 100)
            }
        }
    }
    var body: some View {
        Chart(points) { p in BarMark(x: .value("Miesiąc", String(p.month)), y: .value("PLN", p.amount)).foregroundStyle(by: .value("Rodzaj", p.kind)).position(by: .value("Rodzaj", p.kind)) }
            .chartForegroundStyleScale(["Przychody": Color.blue, "Wydatki": Color.orange]).frame(height: 190)
    }
}
private struct HomeFinanceEditor: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    let original: Record
    @State private var title: String
    @State private var amount: String
    @State private var kind: String
    @State private var date: Date
    @State private var monthly: Bool
    @State private var category: String
    @State private var note: String
    @State private var error: String?
    @State private var recurring = false
    @State private var recurringRepeat = "monthly"
    init(original: Record) {
        self.original = original
        _title = State(initialValue: original.title)
        let savedAmount = original.evFields["amountCents"]?.integerValue
        _amount = State(initialValue: savedAmount.map { String(format: "%.2f", Double($0) / 100) } ?? "")
        _category = State(initialValue: original.evFields["financeCategory"]?.stringValue ?? (original.evFields["financeKind"]?.stringValue == "salary" ? "Wynagrodzenie" : "Pozostałe"))
        _kind = State(initialValue: original.evFields["financeKind"]?.stringValue ?? "expense")
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX")
        _monthly = State(initialValue: original.evFields["datePrecision"]?.stringValue == "month")
        _date = State(initialValue: f.date(from: original.evFields["financeDay"]?.stringValue ?? "") ?? Date())
        _note = State(initialValue: original.notes)
    }
    var body: some View {
        NavigationStack {
            Form {
                Picker("Rodzaj", selection: $kind) { ForEach(["salary", "income", "expense"], id: \.self) { Text(HomeFinance.kinds[$0]!).tag($0) } }
                Picker("Kategoria", selection: $category) { ForEach(HomeFinance.categories, id: \.self) { Text($0).tag($0) } }
                TextField("Opis", text: $title).accessibilityIdentifier("finance-title")
                TextField("Kwota w PLN", text: $amount).keyboardType(.decimalPad).accessibilityIdentifier("finance-amount")
                Toggle("Znam tylko miesiąc", isOn: $monthly)
                if monthly {
                    HStack {
                        Picker("Miesiąc", selection: Binding(get: { Calendar.current.component(.month, from: date) }, set: { updatePeriod(month: $0) })) {
                            ForEach(1...12, id: \.self) { Text(Calendar.current.monthSymbols[$0 - 1].capitalized).tag($0) }
                        }
                        Picker("Rok", selection: Binding(get: { Calendar.current.component(.year, from: date) }, set: { updatePeriod(year: $0) })) {
                            ForEach(2000...(Calendar.current.component(.year, from: Date()) + 5), id: \.self) { Text(String($0)).tag($0) }
                        }
                    }
                } else { DatePicker("Data", selection: $date, displayedComponents: .date) }
                TextField("Notatka", text: $note, axis: .vertical)
                if kind == "expense" {
                    if let pid = original.evFields["paymentID"]?.stringValue, store.records.contains(where: { FinancePlan.isPayment($0) && $0.id.uuidString.uppercased() == pid.uppercased() }) {
                        Text("Stały wydatek — w kolejnych miesiącach do wybrania w sekcji „Stałe wydatki”.").font(BrandFont.caption).foregroundStyle(.secondary)
                    } else {
                        Toggle("Stały wydatek — proponuj w kolejnych miesiącach", isOn: $recurring).accessibilityIdentifier("finance-recurring")
                        if recurring { Picker("Jak często", selection: $recurringRepeat) { Text("Co miesiąc").tag("monthly"); Text("Co kwartał").tag("quarterly"); Text("Co rok").tag("yearly") } }
                    }
                }
                if let error { Text(error).foregroundStyle(.red) }
            }.navigationTitle("Wpis finansowy")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Anuluj") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) { Button("Zapisz") {
                        guard let cents = HomeFinance.cents(amount), !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { error = "Podaj opis i dodatnią kwotę z maksymalnie dwoma miejscami po przecinku."; return }
                        var r = original; r.title = title; r.notes = note
                        var fields = original.evFields
                        fields["entity"] = .string("homeFinance"); fields["financeKind"] = .string(kind)
                        fields["financeDay"] = .string(monthly ? String(HomeFinance.day(date).prefix(7)) + "-01" : HomeFinance.day(date))
                        fields["financeCategory"] = .string(category)
                        fields["amountCents"] = .integer(cents); fields["datePrecision"] = .string(monthly ? "month" : "day")
                        if recurring && kind == "expense" && (fields["paymentID"]?.stringValue ?? "").isEmpty {
                            var probe = r; probe.evFields = fields
                            let t = FinancePlan.templateFrom(probe, repeat: recurringRepeat)
                            if store.save(t) { fields["paymentID"] = .string(t.id.uuidString); fields["paymentPeriod"] = .string(String((fields["financeDay"]?.stringValue ?? "").prefix(7))) }
                        }
                        r.evFields = fields
                        let ok = store.record(r.id) == nil ? store.save(r) : store.saveEdited(r, original: original)
                        if ok { dismiss() } else { error = store.error }
                    } }
                }
        }
    }
    private func updatePeriod(month: Int? = nil, year: Int? = nil) {
        date = Calendar.current.date(from: DateComponents(year: year ?? Calendar.current.component(.year, from: date), month: month ?? Calendar.current.component(.month, from: date), day: 1)) ?? date
    }

}
