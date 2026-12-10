import SwiftUI

/// Dom → Jadłospis: śniadanie, obiad i kolacja na 5 dni, przepisy, do 3 zamienników, składniki do listy zakupów.
struct MealPlanView: View {
    @EnvironmentObject private var store: Store
    @State private var week = MealPlan.weekStart()
    @State private var recipe: MealSlot?
    @State private var swapping: MealSlot?
    @State private var share: SharedContent?
    @State private var notice: String?
    private var plan: Record? { store.records.first { MealPlan.isPlan($0) && $0.id == MealPlan.planID(week) } }
    private var defaultPeople: Int { store.records.filter(MealPlan.isPlan).max { ($0.evFields["week"]?.stringValue ?? "") < ($1.evFields["week"]?.stringValue ?? "") }.map(MealPlan.people) ?? 4 }
    private var weekLabel: String {
        let f = DateFormatter(); f.locale = Locale(identifier: "pl_PL"); f.dateFormat = "d MMM"
        return f.string(from: MealPlan.dayDate(week, 0)) + " – " + f.string(from: MealPlan.dayDate(week, 4))
    }
    var body: some View {
        List {
            Section {
                HStack {
                    Button { week = MealPlan.addWeeks(week, -1) } label: { Image(systemName: "chevron.left").frame(width: 44, height: 44) }.buttonStyle(.borderless).accessibilityLabel("Poprzedni tydzień")
                    Spacer()
                    VStack { Text(weekLabel).font(BrandFont.headline); if week != MealPlan.weekStart() { Button("Bieżący tydzień") { week = MealPlan.weekStart() }.font(BrandFont.caption).buttonStyle(.borderless) } }
                    Spacer()
                    Button { week = MealPlan.addWeeks(week, 1) } label: { Image(systemName: "chevron.right").frame(width: 44, height: 44) }.buttonStyle(.borderless).accessibilityLabel("Następny tydzień")
                }
                Stepper(value: Binding(get: { plan.map(MealPlan.people) ?? defaultPeople }, set: { people in if let plan { save(slots: MealPlan.slots(plan), people: people) } else { pendingPeople = people } }), in: 1...12) {
                    Text("Liczba osób: \(plan.map(MealPlan.people) ?? pendingPeople ?? defaultPeople)")
                }
                Button { save(slots: MealPlan.propose(), people: plan.map(MealPlan.people) ?? pendingPeople ?? defaultPeople); notice = "Zaproponowano jadłospis na tydzień." } label: {
                    Label(plan == nil ? "Zaproponuj jadłospis" : "Zaproponuj nowy jadłospis", systemImage: "fork.knife").font(BrandFont.headline).frame(maxWidth: .infinity, minHeight: 44)
                }.buttonStyle(.borderedProminent).tint(Workspace.home.color).accessibilityIdentifier("meal-propose")
            }
            if let plan {
                let slots = MealPlan.slots(plan)
                ForEach(MealPlan.days.indices, id: \.self) { day in daySection(day, slots: slots) }
                Section {
                    Button { addToShopping(plan) } label: { Label("Składniki do listy zakupów", systemImage: "cart.badge.plus") }.accessibilityIdentifier("meal-to-shopping")
                    NavigationLink { ShoppingListView() } label: { Label("Otwórz listę zakupów", systemImage: "cart") }
                    Button { share = SharedContent(items: [MealPlan.planText(week: week, people: MealPlan.people(plan), slots: slots)]) } label: { Label("Udostępnij jadłospis", systemImage: "square.and.arrow.up") }
                } footer: { Text("Ilości składników są liczone dla \(MealPlan.people(plan)) os.") }
            } else {
                Section { EmptyViewCard(title: "Brak jadłospisu na ten tydzień", text: "Aplikacja zaproponuje śniadanie, obiad i kolację od poniedziałku do piątku. Każde danie możesz zamienić na jedną z trzech wylosowanych propozycji.") }
            }
        }
        .navigationTitle("Jadłospis")
        .sheet(item: $recipe) { slot in RecipeSheet(slot: slot, week: week, swap: { recipe = nil; DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { swapping = slot } }) }
        .sheet(item: $swapping) { slot in SubstituteSheet(slot: slot, slots: plan.map(MealPlan.slots) ?? [:]) { id in
            guard let plan else { return }
            var next = MealPlan.slots(plan); next[slot.key] = id
            save(slots: next, people: MealPlan.people(plan)); notice = "Zamieniono danie."
        } }
        .sheet(item: $share) { ShareSheet(items: $0.items) }
        .alert("Jadłospis", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) { Button("OK") { notice = nil } } message: { Text(notice ?? "") }
    }
    @State private var pendingPeople: Int?
    private func daySection(_ day: Int, slots: [String: String]) -> some View {
        Section(MealPlan.days[day] + " · " + MealPlan.dayDate(week, day).formatted(.dateTime.day().month(.abbreviated).locale(Locale(identifier: "pl_PL")))) {
            ForEach(MealPlan.meals.map(\.0), id: \.self) { meal in mealRow(day: day, meal: meal, slots: slots) }
        }
    }
    private func mealRow(day: Int, meal: String, slots: [String: String]) -> some View {
        let key = MealPlan.slot(day, meal)
        let label = MealPlan.meals.first { $0.0 == meal }?.1 ?? meal
        let dish = MealPlan.dish(slots[key])
        return HStack {
            Button { recipe = MealSlot(key: key) } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text(label.uppercased()).font(BrandFont.caption2.bold()).foregroundStyle(Workspace.home.readableAccent)
                    Text(dish?.name ?? "Brak dania").font(BrandFont.body).foregroundStyle(.primary)
                    if let dish { Label("\(dish.minutes) min", systemImage: "clock").font(BrandFont.caption).foregroundStyle(.secondary) }
                }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityIdentifier("meal-dish")
            Button { swapping = MealSlot(key: key) } label: { Image(systemName: "shuffle").frame(width: 44, height: 44) }
                .buttonStyle(.borderless).accessibilityLabel("Zamienniki: " + label)
        }
    }
    private func save(slots: [String: String], people: Int) {
        guard let updated = MealPlan.planRecord(week: week, people: people, slots: slots, existing: plan) else { return }
        if let plan { store.saveEdited(updated, original: plan) } else { store.save(updated) }
    }
    private func addToShopping(_ plan: Record) {
        var added = 0, updated = 0
        for need in MealPlan.shopping(MealPlan.slots(plan), people: MealPlan.people(plan)) {
            if let existing = store.records.first(where: { MealPlan.isItem($0) && !$0.done && $0.evFields["mealWeek"]?.stringValue == week && $0.title.lowercased() == need.name.lowercased() && $0.evFields["unit"]?.stringValue == need.unit }) {
                guard existing.evFields["quantity"]?.stringValue != need.quantity else { continue }
                var r = existing; r.notes = need.quantity; r.evFields["quantity"] = .string(need.quantity)
                if store.saveEdited(r, original: existing) { updated += 1 }
            } else if store.save(MealPlan.itemRecord(name: need.name, quantity: need.quantity, category: need.category, unit: need.unit, mealWeek: week)) { added += 1 }
        }
        notice = added + updated > 0 ? "Lista zakupów: dodano \(added), zaktualizowano \(updated) pozycji." : "Lista zakupów ma już wszystkie składniki z tego tygodnia."
    }
}
struct MealSlot: Identifiable { let key: String; var id: String { key } }

private struct RecipeSheet: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    let slot: MealSlot; let week: String; let swap: () -> Void
    var body: some View {
        NavigationStack {
            let plan = store.records.first { MealPlan.isPlan($0) && $0.id == MealPlan.planID(week) }
            let people = plan.map(MealPlan.people) ?? 4
            if let dish = MealPlan.dish(plan.map(MealPlan.slots)?[slot.key]) {
                List {
                    Section { Label("ok. \(dish.minutes) min · składniki dla \(people) os.", systemImage: "clock") }
                    Section("Składniki") {
                        ForEach(dish.ingredients, id: \.self) { i in LabeledContent(i.name, value: MealPlan.quantityText(i.amount * Double(people), unit: i.unit)) }
                    }
                    Section("Wskazówki przygotowania") {
                        ForEach(dish.tips.indices, id: \.self) { n in HStack(alignment: .top) { Text("\(n + 1).").bold(); Text(dish.tips[n]) } }
                    }
                    Section { Button { swap() } label: { Label("Zamienniki", systemImage: "shuffle") } }
                }.navigationTitle(dish.name).navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Zamknij") { dismiss() } } }
            } else { ContentUnavailableView("Brak dania", systemImage: "fork.knife") }
        }
    }
}

private struct SubstituteSheet: View {
    @Environment(\.dismiss) private var dismiss
    let slot: MealSlot; let slots: [String: String]; let choose: (String) -> Void
    @State private var offers: [String] = []
    var body: some View {
        NavigationStack {
            List {
                Section { Text("Obecnie: " + (MealPlan.dish(slots[slot.key])?.name ?? "—")).foregroundStyle(.secondary) }
                Section("Wylosowane zamienniki (\(offers.count))") {
                    ForEach(offers, id: \.self) { id in
                        if let d = MealPlan.dish(id) {
                            Button { choose(id); dismiss() } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(d.name).font(BrandFont.headline).foregroundStyle(.primary)
                                    Text("ok. \(d.minutes) min · " + d.ingredients.prefix(4).map(\.name).joined(separator: ", ")).font(BrandFont.caption).foregroundStyle(.secondary)
                                }.padding(.vertical, 4)
                            }.accessibilityIdentifier("meal-offer")
                        }
                    }
                }
                Section { Button { offers = MealPlan.substitutes(slots, key: slot.key) } label: { Label("Losuj ponownie", systemImage: "dice") } }
            }.navigationTitle("Zamiana dania").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Anuluj") { dismiss() } } }
                .onAppear { if offers.isEmpty { offers = MealPlan.substitutes(slots, key: slot.key) } }
        }
    }
}

/// Dom → Wspólna lista zakupów (synchronizowana z Windows przez to samo konto).
struct ShoppingListView: View {
    @EnvironmentObject private var store: Store
    @State private var name = ""
    @State private var quantity = ""
    @State private var category = "Inne"
    @State private var share: SharedContent?
    @State private var confirmClear = false
    private var items: [Record] { store.records.filter(MealPlan.isItem) }
    var body: some View {
        List {
            Section("Dodaj produkt") {
                TextField("Produkt, np. Mleko", text: $name).submitLabel(.done).onSubmit(add).accessibilityIdentifier("shop-name")
                TextField("Ilość, np. 2 l", text: $quantity)
                Picker("Dział", selection: $category) { ForEach(MealPlan.shopCategories, id: \.self) { Text($0) } }
                Button(action: add) { Label("Dodaj", systemImage: "plus.circle.fill") }.disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            let open = items.filter { !$0.done }
            if open.isEmpty { Section { EmptyViewCard(title: "Lista zakupów jest pusta", text: "Dodaj produkt albo przenieś składniki z Jadłospisu. Lista synchronizuje się z komputerem po zalogowaniu tym samym kontem.") } }
            ForEach(MealPlan.shopCategories.filter { c in open.contains { ($0.evFields["category"]?.stringValue ?? "Inne") == c } }, id: \.self) { c in
                Section(c) { ForEach(open.filter { ($0.evFields["category"]?.stringValue ?? "Inne") == c }.sorted { $0.title < $1.title }) { row($0) } }
            }
            let bought = items.filter(\.done)
            if !bought.isEmpty {
                Section("Kupione (\(bought.count))") {
                    ForEach(bought) { row($0) }
                    Button(role: .destructive) { confirmClear = true } label: { Label("Usuń kupione", systemImage: "trash") }
                }
            }
        }
        .navigationTitle("Lista zakupów")
        .toolbar { ToolbarItem(placement: .primaryAction) { Button { share = SharedContent(items: [MealPlan.shoppingText(items)]) } label: { Label("Udostępnij listę", systemImage: "square.and.arrow.up") } } }
        .confirmationDialog("Usunąć kupione pozycje?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Usuń kupione", role: .destructive) { for r in items where r.done { store.delete(r) } }
        } message: { Text("Pozycje znikną z listy na wszystkich zsynchronizowanych urządzeniach.") }
        .sheet(item: $share) { ShareSheet(items: $0.items) }
    }
    private func row(_ r: Record) -> some View {
        Button { var next = r; next.done.toggle(); store.saveEdited(next, original: r) } label: {
            HStack(spacing: 12) {
                Image(systemName: r.done ? "checkmark.square.fill" : "square").font(.system(size: 22)).foregroundStyle(Workspace.home.readableAccent)
                Text(r.title).strikethrough(r.done).foregroundStyle(r.done ? .secondary : .primary)
                Spacer()
                Text(r.evFields["quantity"]?.stringValue ?? "").font(BrandFont.caption).foregroundStyle(.secondary)
            }.frame(minHeight: 36).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel((r.done ? "Kupione: " : "Do kupienia: ") + r.title)
    }
    private func add() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if store.save(MealPlan.itemRecord(name: trimmed, quantity: quantity.trimmingCharacters(in: .whitespaces), category: category)) { name = ""; quantity = "" }
    }
}
