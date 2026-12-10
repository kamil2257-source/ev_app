import SwiftUI

struct PlannerCalendarView: View {
    @EnvironmentObject private var store: Store
    let workspace: Workspace
    @State private var year = PlannerCalendar.calendar.component(.year, from: Date())
    @State private var month = PlannerCalendar.calendar.component(.month, from: Date())
    @State private var selected = Date()
    @State private var editing: Record?
    private let months = ["Styczeń", "Luty", "Marzec", "Kwiecień", "Maj", "Czerwiec", "Lipiec", "Sierpień", "Wrzesień", "Październik", "Listopad", "Grudzień"]
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 7)
    private var occurrences: [PlannerOccurrence] { PlannerCalendar.events(records: store.records, workspace: workspace) }
    private var selectedEvents: [PlannerOccurrence] { occurrences.filter { $0.day == PlannerCalendar.key(selected) } }
    var body: some View {
        List {
            Section {
                HStack {
                    Picker("Miesiąc", selection: Binding(get: { month }, set: { chooseMonth(year, $0) })) { ForEach(1...12, id: \.self) { Text(months[$0 - 1]).tag($0) } }
                    Picker("Rok", selection: Binding(get: { year }, set: { chooseMonth($0, month) })) { ForEach(1900...2100, id: \.self) { Text(String($0)).tag($0) } }
                }
                HStack {
                    Button { move(-1) } label: { Image(systemName: "chevron.left").frame(minWidth: 40, minHeight: 32) }.accessibilityLabel("Poprzedni miesiąc").disabled(year == 1900 && month == 1)
                    Spacer()
                    Button("Dzisiaj") { let now = Date(); year = PlannerCalendar.calendar.component(.year, from: now); month = PlannerCalendar.calendar.component(.month, from: now); selected = now }
                    Spacer()
                    Button { move(1) } label: { Image(systemName: "chevron.right").frame(minWidth: 40, minHeight: 32) }.accessibilityLabel("Następny miesiąc").disabled(year == 2100 && month == 12)
                }.buttonStyle(.borderless)
                calendarGrid
                Label("Zaznaczone dni mają zaplanowane wpisy", systemImage: "circle.fill").font(BrandFont.caption).foregroundStyle(.secondary)
            }
            Section {
                if selectedEvents.isEmpty { EmptyViewCard(title: "Ten dzień jest wolny", text: "Brak zaplanowanych wpisów.") }
                ForEach(selectedEvents) { event in
                    NavigationLink { DetailView(id: event.entry.id) } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(event.deadline && event.reminder ? "Termin i przypomnienie" : event.reminder ? "Przypomnienie" : "Zaplanowany termin").font(BrandFont.caption).foregroundStyle(workspace.readableAccent)
                            RecordRow(entry: event.entry)
                            if event.reminder { Text("Przypomnienie: " + event.entry.reminderDate.formatted(date: .omitted, time: .shortened)).font(BrandFont.caption).foregroundStyle(.secondary) }
                        }
                    }
                }
                Button { addTask() } label: { Label("Dodaj zadanie na ten dzień", systemImage: "plus.circle.fill") }
                    .accessibilityIdentifier("calendar-add-task")
            } header: {
                Text(selected.formatted(.dateTime.weekday(.wide).day().month(.wide).year()).capitalized)
            }
            Section { NavigationLink { DatesView(workspace: workspace) } label: { Label("Lista wszystkich terminów", systemImage: "list.bullet") } }
        }.navigationTitle("Kalendarz").navigationBarTitleDisplayMode(.inline).tint(workspace.readableAccent)
            .environment(\.calendar, PlannerCalendar.calendar)
            .sheet(item: $editing) { EditorView(initial: $0) }
    }
    private var calendarGrid: some View {
        let counts = Dictionary(grouping: occurrences, by: \.day).mapValues { $0.count }
        return LazyVGrid(columns: columns, spacing: 6) {
            ForEach(["Pn", "Wt", "Śr", "Cz", "Pt", "Sb", "Nd"], id: \.self) { Text($0).font(BrandFont.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.bottom, 4) }
            ForEach(PlannerCalendar.days(year: year, month: month)) { day in
                let count = counts[day.key] ?? 0
                let active = day.key == PlannerCalendar.key(selected)
                let today = PlannerCalendar.calendar.isDateInToday(day.date)
                Button {
                    selected = day.date
                    year = PlannerCalendar.calendar.component(.year, from: day.date)
                    month = PlannerCalendar.calendar.component(.month, from: day.date)
                } label: {
                    VStack(spacing: 4) {
                        Text(String(day.number)).font(BrandFont.subheadline.weight(active ? .bold : .regular))
                        if count > 0 { Circle().fill(active ? Color.black : workspace.readableAccent).frame(width: 5, height: 5) }
                        else { Color.clear.frame(width: 5, height: 5) }
                    }.frame(maxWidth: .infinity, minHeight: 43)
                        .foregroundStyle(active ? Color.black : day.inMonth ? Color.primary : Color.secondary)
                        .background(active ? workspace.color : count > 0 ? workspace.color.opacity(0.13) : Color.clear, in: RoundedRectangle(cornerRadius: 10))
                        .overlay { if today { RoundedRectangle(cornerRadius: 10).stroke(workspace.readableAccent, lineWidth: 1.3) } }
                        .opacity(day.inMonth ? 1 : 0.55)
                }.buttonStyle(.plain)
                    .accessibilityIdentifier("calendar-day-" + day.key)
                    .disabled(!(1900...2100).contains(PlannerCalendar.calendar.component(.year, from: day.date)))
                    .accessibilityLabel(day.date.formatted(date: .long, time: .omitted) + "; zaplanowane wpisy: \(count)")
                    .accessibilityAddTraits(active ? .isSelected : [])
            }
        }.padding(.vertical, 6)
    }
    private func chooseMonth(_ newYear: Int, _ newMonth: Int) { guard let value = PlannerCalendar.date(year: newYear, month: newMonth) else { return }; year = newYear; month = newMonth; selected = value }
    private func move(_ offset: Int) { guard let first = PlannerCalendar.date(year: year, month: month), let target = PlannerCalendar.calendar.date(byAdding: .month, value: offset, to: first) else { return }; chooseMonth(PlannerCalendar.calendar.component(.year, from: target), PlannerCalendar.calendar.component(.month, from: target)) }
    private func addTask() { var value = Record(); value.workspace = workspace; value.kind = .task; value.hasDate = true; value.date = selected; editing = value }
}
