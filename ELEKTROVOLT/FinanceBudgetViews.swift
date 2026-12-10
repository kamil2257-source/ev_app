import SwiftUI

/// Finanse 3.0 (iPhone): karta budżetu z ostrzeżeniem i lista płatności z „Zapłacone”.
struct FinanceBudgetSection: View {
    @EnvironmentObject private var store: Store
    let month: String
    @State private var editingBudget = false
    var body: some View {
        let s = FinancePlan.budgetStatus(store.records, month: month)
        Section("Budżet miesiąca") {
            if s.limit == 0 {
                Text("Ustaw limit wydatków, a aplikacja ostrzeże Cię, zanim go przekroczysz.").font(BrandFont.subheadline).foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(HomeFinance.money(s.spent)).font(BrandFont.number(26, .bold))
                        Text("z " + HomeFinance.money(s.limit)).font(BrandFont.subheadline).foregroundStyle(.secondary)
                    }
                    ProgressView(value: Double(min(s.spent, s.limit)), total: Double(max(s.limit, 1))).tint(color(s.level))
                    Text(message(s)).font(BrandFont.subheadline.weight(s.level == .ok ? .regular : .semibold)).foregroundStyle(s.level == .ok ? Color.secondary : color(s.level))
                        .accessibilityIdentifier("budget-message")
                }.padding(.vertical, 4)
                ForEach(s.categories) { c in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack { Text(c.name).font(BrandFont.subheadline.bold()); Spacer(); Text(HomeFinance.money(c.spent) + " / " + HomeFinance.money(c.limit)).font(BrandFont.caption).foregroundStyle(.secondary) }
                        ProgressView(value: Double(min(c.spent, c.limit)), total: Double(max(c.limit, 1))).tint(color(c.level))
                    }
                }
            }
            Button { editingBudget = true } label: { Label(s.limit == 0 ? "Ustaw budżet" : "Zmień budżet", systemImage: "gauge.with.needle") }.accessibilityIdentifier("budget-edit")
        }
        .sheet(isPresented: $editingBudget) { BudgetEditor() }
    }
    private func color(_ l: FinancePlan.Level) -> Color { l == .over ? .red : l == .warn ? .orange : Workspace.home.color }
    private func message(_ s: FinancePlan.BudgetStatus) -> String {
        switch s.level {
        case .over: return "Budżet przekroczony o " + HomeFinance.money(-s.left) + "."
        case .warn: return "Wykorzystano \(s.percent)% budżetu. Zostało " + HomeFinance.money(s.left) + "."
        default: return "Zostało " + HomeFinance.money(s.left) + " do końca miesiąca."
        }
    }
}

struct FinancePaymentsSection: View {
    @EnvironmentObject private var store: Store
    @State private var editing: PaymentDraft?
    @State private var notice: String?
    private var payments: [Record] { store.records.filter { FinancePlan.isPayment($0) && !$0.done && $0.reminderEnabled }.sorted { ($0.evFields["dueDay"]?.stringValue ?? "") < ($1.evFields["dueDay"]?.stringValue ?? "") } }
    var body: some View {
        Section("Płatności z przypomnieniem") {
            if payments.isEmpty {
                Text("Dodaj opłatę z terminem (prąd, rata). Przypomnienie przyjdzie przed terminem, a „Zapłacone” zapisze wydatek w miesiącu tego terminu i ustawi kolejny.").font(BrandFont.subheadline).foregroundStyle(.secondary)
            }
            ForEach(payments) { p in row(p) }
            Button { editing = PaymentDraft(record: nil) } label: { Label("Dodaj płatność", systemImage: "plus.circle.fill") }.accessibilityIdentifier("payment-add")
        }
        .sheet(item: $editing) { PaymentEditor(original: $0.record, recurring: $0.recurring) }
        .alert("Płatność", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) { Button("OK") { notice = nil } } message: { Text(notice ?? "") }
    }
    private func row(_ p: Record) -> some View {
        let today = HomeFinance.day(Date()), due = p.evFields["dueDay"]?.stringValue ?? today
        let days = FinancePlan.daysBetween(today, due), remind = Int(FinancePlan.int(p.evFields["remindDays"]))
        let when = days < 0 ? "Po terminie \(-days) dni" : days == 0 ? "Termin dziś" : days == 1 ? "Termin jutro" : "Za \(days) dni"
        let tint: Color = days < 0 ? .red : days <= remind ? .orange : .secondary
        return HStack(spacing: 10) {
            Button { editing = PaymentDraft(record: p) } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text(p.title).font(BrandFont.headline).foregroundStyle(.primary)
                    Text(FinancePlan.repeatLabel(p.evFields["repeat"]?.stringValue ?? "") + " · " + (p.evFields["financeCategory"]?.stringValue ?? "")).font(BrandFont.caption).foregroundStyle(.secondary)
                    Text(when).font(BrandFont.caption.bold()).foregroundStyle(tint)
                }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(.plain)
            Text(HomeFinance.money(FinancePlan.int(p.evFields["amountCents"]))).font(BrandFont.headline).monospacedDigit()
            Button {
                let result = FinancePlan.pay(p, records: store.records, today: today)
                let period = FinanceMonth.label(String(due.prefix(7)))
                if (result.expense.map { store.save($0) } ?? true) && store.saveEdited(result.updated, original: p) {
                    notice = (result.expense != nil ? "Zapisano wydatek " + HomeFinance.money(FinancePlan.int(p.evFields["amountCents"])) + " za " + period : "Wydatek za " + period + " był już zapisany") + (result.updated.done ? "." : ". Następny termin: " + (result.updated.evFields["dueDay"]?.stringValue ?? "") + ".")
                }
            } label: { Image(systemName: "checkmark.circle.fill").font(.system(size: 28)).foregroundStyle(Workspace.home.color) }
                .buttonStyle(.borderless).accessibilityLabel("Zapłacone: " + p.title).accessibilityIdentifier("payment-pay")
        }
    }
}
struct PaymentDraft: Identifiable { let id = UUID(); let record: Record?; var recurring = false }

struct BudgetEditor: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var limit = ""
    @State private var categories: [String: String] = [:]
    @State private var error: String?
    private let spendCategories = HomeFinance.categories.filter { !["Wynagrodzenie", "Praca dodatkowa", "Sprzedaż", "Premie i prezenty", "Zwroty"].contains($0) }
    var body: some View {
        NavigationStack {
            Form {
                Section { TextField("Limit miesięczny (PLN)", text: $limit).keyboardType(.decimalPad).accessibilityIdentifier("budget-limit") } header: { Text("Wszystkie wydatki") } footer: { Text("Ostrzeżenie pojawia się po wykorzystaniu 80% limitu i po jego przekroczeniu.") }
                Section("Limity kategorii (opcjonalnie)") {
                    ForEach(spendCategories, id: \.self) { c in
                        HStack { Text(c); Spacer(); TextField("bez limitu", text: Binding(get: { categories[c] ?? "" }, set: { categories[c] = $0 })).keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(maxWidth: 130) }
                    }
                }
                if let error { Text(error).foregroundStyle(.red) }
            }
            .navigationTitle("Budżet").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Anuluj") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Zapisz") { save() }.accessibilityIdentifier("budget-save") }
            }
            .onAppear {
                guard let b = store.records.first(where: FinancePlan.isBudget) else { return }
                let l = FinancePlan.int(b.evFields["monthlyLimitCents"]); if l > 0 { limit = Self.text(l) }
                if case .object(let map)? = b.evFields["categoryLimits"] { for (k, v) in map { categories[k] = Self.text(FinancePlan.int(v)) } }
            }
        }
    }
    static func text(_ cents: Int64) -> String { cents % 100 == 0 ? String(cents / 100) : String(format: "%.2f", Double(cents) / 100).replacingOccurrences(of: ".", with: ",") }
    /// Puste pole = 0 (bez limitu); niepoprawna kwota = nil.
    private func parse(_ t: String) -> Int64? { let s = t.trimmingCharacters(in: .whitespaces); return s.isEmpty ? 0 : HomeFinance.cents(s) }
    private func save() {
        guard let monthly = parse(limit) else { error = "Wpisz limit jako kwotę, np. 6000 lub 6000,50."; return }
        var limits: [String: Int64] = [:]
        for (k, v) in categories { guard let value = parse(v) else { error = "Niepoprawna kwota w kategorii „\(k)”."; return }; if value > 0 { limits[k] = value } }
        let existing = store.records.first(where: FinancePlan.isBudget)
        let r = FinancePlan.budgetRecord(existing: existing, monthlyLimit: monthly, categoryLimits: limits)
        let ok = existing.map { store.saveEdited(r, original: $0) } ?? store.save(r)
        if ok { dismiss() }
    }
}

struct PaymentEditor: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    let original: Record?
    var recurring = false
    @State private var notify = true
    @State private var title = ""
    @State private var amount = ""
    @State private var due = Date()
    @State private var repeatKey = "monthly"
    @State private var remind = 3
    @State private var category = "Dom i rachunki"
    @State private var notes = ""
    @State private var error: String?
    @State private var confirmDelete = false
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Nazwa, np. Prąd", text: $title).accessibilityIdentifier("payment-title")
                    TextField("Kwota (PLN)", text: $amount).keyboardType(.decimalPad).accessibilityIdentifier("payment-amount")
                    DatePicker("Najbliższy termin", selection: $due, displayedComponents: .date)
                    Picker("Powtarzanie", selection: $repeatKey) { ForEach(FinancePlan.repeats, id: \.0) { Text($0.1).tag($0.0) } }
                    Toggle("Przypominaj przed terminem", isOn: $notify)
                    if notify { Stepper("Przypomnij \(remind) dni przed", value: $remind, in: 0...30) }
                    Picker("Kategoria", selection: $category) { ForEach(HomeFinance.categories, id: \.self) { Text($0) } }
                } footer: { Text("W każdym miesiącu ten wydatek będzie do wybrania w sekcji „Stałe wydatki”. Z przypomnieniem powiadomienie pojawi się o 9:00 przed terminem — na iPhonie i na komputerze.") }
                Section("Notatka") { TextField("np. numer konta odbiorcy", text: $notes, axis: .vertical) }
                if let error { Text(error).foregroundStyle(.red) }
                if original != nil { Section { Button(notify ? "Usuń płatność" : "Usuń stały wydatek", role: .destructive) { confirmDelete = true } } }
            }
            .navigationTitle(original == nil ? (recurring ? "Nowy stały wydatek" : "Nowa płatność") : (notify ? "Płatność" : "Stały wydatek")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Anuluj") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Zapisz") { save() }.accessibilityIdentifier("payment-save") }
            }
            .confirmationDialog("Usunąć płatność?", isPresented: $confirmDelete, titleVisibility: .visible) { Button("Usuń", role: .destructive) { if let o = original { store.delete(o) }; dismiss() } }
            .onAppear {
                guard let o = original else { if recurring { notify = false; remind = 0; category = "Abonamenty" }; return }
                notify = o.reminderEnabled || o.done
                title = o.title; notes = o.notes; amount = BudgetEditorText.text(FinancePlan.int(o.evFields["amountCents"]))
                repeatKey = o.evFields["repeat"]?.stringValue ?? "monthly"; remind = Int(FinancePlan.int(o.evFields["remindDays"])); category = o.evFields["financeCategory"]?.stringValue ?? category
                if let d = o.evFields["dueDay"]?.stringValue, let p = FinancePlan.parts(d), let date = Calendar.current.date(from: DateComponents(year: p.0, month: p.1, day: p.2, hour: 12)) { due = date }
            }
        }
    }
    private func save() {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { error = "Wpisz nazwę płatności."; return }
        guard let cents = HomeFinance.cents(amount) else { error = "Wpisz kwotę, np. 120,50."; return }
        let r = FinancePlan.paymentRecord(existing: original, title: t, amount: cents, dueDay: HomeFinance.day(due), repeat: repeatKey, remindDays: notify ? remind : 0, category: category, notes: notes, notify: notify)
        let ok = original.map { store.saveEdited(r, original: $0) } ?? store.save(r)
        if ok { store.scheduleNotifications(); dismiss() }
    }
}
enum BudgetEditorText { static func text(_ cents: Int64) -> String { cents % 100 == 0 ? String(cents / 100) : String(format: "%.2f", Double(cents) / 100).replacingOccurrences(of: ".", with: ",") } }

/// Nazwa miesiąca po polsku: „grudzień 2026”.
enum FinanceMonth {
    static func label(_ month: String) -> String {
        let p = month.split(separator: "-").compactMap { Int($0) }
        guard p.count >= 2, let d = Calendar.current.date(from: DateComponents(year: p[0], month: p[1], day: 1)) else { return month }
        let f = DateFormatter(); f.locale = Locale(identifier: "pl_PL"); f.dateFormat = "LLLL yyyy"; return f.string(from: d)
    }
    static func previous(_ month: String) -> String {
        let p = month.split(separator: "-").compactMap { Int($0) }; guard p.count >= 2 else { return month }
        return p[1] == 1 ? String(format: "%04d-12", p[0] - 1) : String(format: "%04d-%02d", p[0], p[1] - 1)
    }
}

/// 3.1.1: stałe wydatki w miesiącu (zaznacz i dodaj), pomijanie miesiąca, kopiowanie z poprzedniego miesiąca, sprzątanie powtórzeń.
struct FinanceRecurringSection: View {
    @EnvironmentObject private var store: Store
    let month: String
    @State private var unchecked: Set<UUID> = []
    @State private var editing: PaymentDraft?
    @State private var copying = false
    @State private var removing: FinancePlan.PlanItem?
    @State private var cleaning: FinancePlan.DuplicateGroup?
    @State private var notice: String?
    @AppStorage("ev-finance-dup-ok") private var dupOK = ""
    private var plan: [FinancePlan.PlanItem] { FinancePlan.monthPlan(store.records, month: month) }
    private var groups: [FinancePlan.DuplicateGroup] { FinancePlan.duplicates(store.records.filter { $0.workspace == .home }).filter { !dupOK.contains($0.keep.id.uuidString) } }
    private var picked: [FinancePlan.PlanItem] { plan.filter { $0.state == "pending" && !unchecked.contains($0.id) } }
    var body: some View {
        Group {
            if !groups.isEmpty {
                Section {
                    ForEach(groups) { g in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(g.keep.title).font(BrandFont.headline)
                            Text("\(g.extra.count + 1) wpisy · \(FinanceMonth.label(String((FinancePlan.str(g.keep, "paymentPeriod").isEmpty ? FinancePlan.str(g.keep, "financeDay") : FinancePlan.str(g.keep, "paymentPeriod")).prefix(7)))) · po \(HomeFinance.money(FinancePlan.int(g.keep.evFields["amountCents"])))").font(BrandFont.caption).foregroundStyle(.secondary)
                            HStack {
                                Button("Zostaw jeden, usuń \(g.extra.count)") { cleaning = g }.buttonStyle(.borderedProminent).accessibilityIdentifier("dup-clean")
                                Button("To nie pomyłka") { dupOK += g.keep.id.uuidString + "," }.buttonStyle(.bordered)
                            }
                        }.padding(.vertical, 4)
                    }
                } header: { Text("Powtórzone wydatki") } footer: { Text("Ten sam wydatek zapisano kilka razy w jednym miesiącu.") }
            }
            Section {
                if plan.isEmpty {
                    Text("Czynsz, prąd, abonamenty, raty — dodaj je raz, a w każdym miesiącu odhaczysz je tutaj jednym dotknięciem. Możesz też włączyć przypomnienie przed terminem.").font(BrandFont.subheadline).foregroundStyle(.secondary)
                } else {
                    let due = plan.filter { $0.state == "pending" }.reduce(Int64(0)) { $0 + FinancePlan.int($1.record.evFields["amountCents"]) }
                    if due > 0 {
                        HStack { Text("Do zapłaty").foregroundStyle(.secondary); Spacer(); Text(HomeFinance.money(due)).font(BrandFont.headline).monospacedDigit() }
                    } else {
                        Label("Wszystko na ten miesiąc zapłacone", systemImage: "checkmark.circle.fill").foregroundStyle(FinanceStyle.income).font(BrandFont.subheadline.bold())
                    }
                }
                ForEach(plan) { item in row(item) }
                if picked.count > 1 {
                    Button { addPicked() } label: { Label("Oznacz wszystkie jako zapłacone (\(picked.count))", systemImage: "checkmark.circle") }
                        .accessibilityIdentifier("plan-add")
                }
                Button { editing = PaymentDraft(record: nil, recurring: true) } label: { Label("Stała opłata", systemImage: "plus") }.accessibilityIdentifier("payment-add")
                Button { copying = true } label: { Label("Z poprzedniego miesiąca", systemImage: "doc.on.doc") }.accessibilityIdentifier("plan-copy")
            } header: {
                HStack { Text("Stałe opłaty"); Spacer(); if !plan.isEmpty { Text("\(plan.filter { $0.state == "added" }.count) z \(plan.count) zapłacone") } }
            } footer: {
                if !plan.isEmpty { Text("Przesuń wiersz w lewo, aby pominąć opłatę w tym miesiącu albo cofnąć zapłatę.") }
            }
        }
        .onChange(of: month) { _, _ in unchecked = [] }
        .sheet(item: $editing) { PaymentEditor(original: $0.record, recurring: $0.recurring) }
        .sheet(isPresented: $copying) { CopyPreviousSheet(month: month) }
        .confirmationDialog("Usunąć „\(removing?.record.title ?? "")” z miesiąca \(FinanceMonth.label(month))?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), titleVisibility: .visible) {
            Button("Usuń z miesiąca", role: .destructive) { if let item = removing { skip(item) }; removing = nil }
        } message: { Text("Wydatek zniknie z tego miesiąca i wróci w kolejnych.") }
        .confirmationDialog("Usunąć \(cleaning?.extra.count ?? 0) powtórzone wpisy „\(cleaning?.keep.title ?? "")”?", isPresented: Binding(get: { cleaning != nil }, set: { if !$0 { cleaning = nil } }), titleVisibility: .visible) {
            Button("Usuń powtórzenia", role: .destructive) { if let g = cleaning { for r in g.extra { store.delete(r) }; notice = "Zostawiono jeden wpis „\(g.keep.title)”." }; cleaning = nil }
        }
        .alert("Stałe opłaty", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) { Button("OK") { notice = nil } } message: { Text(notice ?? "") }
    }
    private func row(_ item: FinancePlan.PlanItem) -> some View {
        let r = item.record, today = HomeFinance.day(Date()), days = FinancePlan.daysBetween(today, item.day), day = FinanceStyle.dayMonth(item.day)
        let when = item.state == "added" ? "Zapłacone " + day : item.state == "skipped" ? "Pominięte w tym miesiącu" : days < 0 ? "Po terminie · " + day : days == 0 ? "Dziś" : days == 1 ? "Jutro" : days <= 3 ? "Za \(days) dni" : day
        let tint: Color = item.state == "added" ? FinanceStyle.income : item.state == "skipped" ? .secondary : days < 0 ? .red : days <= 3 ? .orange : .secondary
        return HStack(spacing: 10) {
            Image(systemName: item.state == "added" ? "checkmark.circle.fill" : item.state == "skipped" ? "minus.circle" : "circle")
                .font(.system(size: 22)).foregroundStyle(item.state == "added" ? FinanceStyle.income : days < 0 && item.state == "pending" ? .red : .secondary)
                .accessibilityHidden(true)
            Button { editing = PaymentDraft(record: r) } label: {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(r.title).font(BrandFont.headline).strikethrough(item.state == "skipped").foregroundStyle(item.state == "pending" ? Color.primary : Color.secondary)
                        if r.reminderEnabled { Image(systemName: "bell.fill").font(.system(size: 11)).foregroundStyle(.secondary).accessibilityLabel("z przypomnieniem") }
                    }
                    Text(when).font(BrandFont.caption.bold()).foregroundStyle(tint)
                }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(.plain)
            VStack(alignment: .trailing, spacing: 4) {
                Text(HomeFinance.money(FinancePlan.int(r.evFields["amountCents"]))).font(BrandFont.headline).monospacedDigit().foregroundStyle(item.state == "pending" ? Color.primary : Color.secondary)
                if item.state == "pending" {
                    Button { pay(item) } label: { Label("Zapłacone", systemImage: "checkmark") }
                        .buttonStyle(.borderedProminent).controlSize(.small).accessibilityIdentifier("plan-pay-" + r.title)
                }
            }
        }
        .opacity(item.state == "skipped" ? 0.65 : 1)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if item.state == "pending" { Button { skip(item) } label: { Label("Pomiń", systemImage: "forward") }.tint(.gray) }
            else if item.state == "added" { Button(role: .destructive) { removing = item } label: { Label("Cofnij", systemImage: "arrow.uturn.backward") } }
            else { Button { _ = store.saveEdited(FinancePlan.unskip(item.record, month: month), original: item.record) } label: { Label("Przywróć", systemImage: "arrow.uturn.backward") }.tint(.blue) }
        }
        .contextMenu { menu(item) }
    }
    private func pay(_ item: FinancePlan.PlanItem) {
        guard let p = store.record(item.id) else { return }
        let result = FinancePlan.settle(p, records: store.records, period: month, today: HomeFinance.day(Date()))
        if let e = result.expense { _ = store.save(e) }
        _ = store.saveEdited(result.updated, original: p)
        store.scheduleNotifications()
    }
    @ViewBuilder private func menu(_ item: FinancePlan.PlanItem) -> some View {
        if item.state == "skipped" { Button { if store.saveEdited(FinancePlan.unskip(item.record, month: month), original: item.record) { unchecked.remove(item.id) } } label: { Label("Przywróć w tym miesiącu", systemImage: "arrow.uturn.backward") } }
        else if item.state == "added" { Button(role: .destructive) { removing = item } label: { Label("Cofnij zapłatę (usuń z miesiąca)", systemImage: "arrow.uturn.backward") } }
        else { Button { skip(item) } label: { Label("Pomiń w tym miesiącu", systemImage: "forward") } }
        Button { editing = PaymentDraft(record: item.record) } label: { Label("Zmień stałą opłatę", systemImage: "pencil") }
    }
    private func skip(_ item: FinancePlan.PlanItem) {
        guard let p = store.record(item.id) else { return }
        let result = FinancePlan.skip(p, records: store.records, month: month)
        for r in result.remove { store.delete(r) }
        if store.saveEdited(result.updated, original: p) { notice = "„\(p.title)” pominięte w miesiącu \(FinanceMonth.label(month)). Wróci w kolejnych miesiącach." }
    }
    private func addPicked() {
        let today = HomeFinance.day(Date()); var added = 0
        for item in picked {
            guard let p = store.record(item.id) else { continue }
            let result = FinancePlan.settle(p, records: store.records, period: month, today: today)
            if let e = result.expense, store.save(e) { added += 1 }
            _ = store.saveEdited(result.updated, original: p)
        }
        store.scheduleNotifications()
        notice = "Zapisano \(added) stałych opłat w miesiącu \(FinanceMonth.label(month))."
    }
}

private struct CopyPreviousSheet: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    let month: String
    @State private var unchecked: Set<UUID> = []
    @State private var remember = true
    private var candidates: [Record] {
        let prev = FinanceMonth.previous(month)
        let all = store.records.filter { $0.workspace == .home && $0.evFields["entity"]?.stringValue == "homeFinance" }
        let here = Set(all.filter { FinancePlan.str($0, "financeDay").hasPrefix(month + "-") }.map { $0.title.trimmingCharacters(in: .whitespaces).lowercased() })
        var seen = Set<String>()
        return all.filter { FinancePlan.str($0, "financeKind") == "expense" && FinancePlan.str($0, "financeDay").hasPrefix(prev + "-") && FinancePlan.str($0, "paymentID").isEmpty }
            .sorted { FinancePlan.str($0, "financeDay") < FinancePlan.str($1, "financeDay") }
            .filter { let k = $0.title.trimmingCharacters(in: .whitespaces).lowercased(); if here.contains(k) || seen.contains(k) { return false }; seen.insert(k); return true }
    }
    var body: some View {
        NavigationStack {
            Form {
                if candidates.isEmpty {
                    Text("W miesiącu \(FinanceMonth.label(FinanceMonth.previous(month))) nie ma wydatków, których brakuje w tym miesiącu.").foregroundStyle(.secondary)
                } else {
                    Section { ForEach(candidates) { r in
                        Button { if unchecked.contains(r.id) { unchecked.remove(r.id) } else { unchecked.insert(r.id) } } label: {
                            HStack {
                                Image(systemName: unchecked.contains(r.id) ? "square" : "checkmark.square.fill").font(.system(size: 22)).foregroundStyle(Workspace.home.color)
                                VStack(alignment: .leading) { Text(r.title).foregroundStyle(.primary); Text(r.evFields["financeCategory"]?.stringValue ?? "Pozostałe").font(BrandFont.caption).foregroundStyle(.secondary) }
                                Spacer(); Text(HomeFinance.money(FinancePlan.int(r.evFields["amountCents"]))).monospacedDigit().foregroundStyle(.primary)
                            }
                        }
                    } } header: { Text("Zaznacz wydatki, które powtarzają się w miesiącu \(FinanceMonth.label(month))") }
                    Section { Toggle("Zapamiętaj jako stałe wydatki", isOn: $remember) } footer: { Text("W kolejnych miesiącach będą do wybrania w sekcji „Stałe wydatki”.") }
                }
            }
            .navigationTitle("Z poprzedniego miesiąca").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Anuluj") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Dodaj") { copy() }.disabled(candidates.allSatisfy { unchecked.contains($0.id) }).accessibilityIdentifier("copy-confirm") }
            }
        }
    }
    private func copy() {
        for src in candidates where !unchecked.contains(src.id) {
            var e = Record(); e.workspace = .home; e.kind = .note; e.title = src.title; e.notes = src.notes
            let monthly = FinancePlan.str(src, "datePrecision") == "month"
            let anchor = FinancePlan.parts(FinancePlan.str(src, "financeDay"))?.2 ?? 1
            var probe = Record(); probe.ev = .object(["anchorDay": .integer(Int64(anchor)), "dueDay": .string(FinancePlan.str(src, "financeDay"))])
            var f: [String: EVJSONValue] = ["entity": .string("homeFinance"), "financeKind": .string("expense"), "financeDay": .string(monthly ? month + "-01" : FinancePlan.occurrenceDay(probe, month: month)), "amountCents": .integer(FinancePlan.int(src.evFields["amountCents"])), "datePrecision": .string(monthly ? "month" : "day"), "financeCategory": .string(src.evFields["financeCategory"]?.stringValue ?? "Pozostałe")]
            e.ev = .object(f)
            if remember {
                let t = FinancePlan.templateFrom(e, repeat: "monthly")
                if store.save(t) { f["paymentID"] = .string(t.id.uuidString); f["paymentPeriod"] = .string(month); e.ev = .object(f) }
            }
            store.save(e)
        }
        dismiss()
    }
}
