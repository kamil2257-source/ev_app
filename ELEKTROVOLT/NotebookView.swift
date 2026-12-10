import SwiftUI

/// Notatnik (Dom i Praca): numerowana lista notatek, edytor z paskiem tytułu i kartką w linie, udostępnianie.
/// Dane: zwykłe wpisy .note bez ev.entity — te same co w Notatniku Windows.
enum Notebook {
    static func isNote(_ r: Record) -> Bool { r.kind == .note && (r.evFields["entity"]?.stringValue ?? "").isEmpty && r.workHours == nil }
    static func notes(_ records: [Record], _ workspace: Workspace) -> [Record] { records.filter { $0.workspace == workspace && isNote($0) } }
    /// Stałe numery: kolejność utworzenia (jak numery zadań), niezależnie od sortowania listy.
    static func numbers(_ notes: [Record]) -> [UUID: Int] {
        var result: [UUID: Int] = [:]
        for (index, note) in notes.sorted(by: { ($0.created, $0.id.uuidString) < ($1.created, $1.id.uuidString) }).enumerated() { result[note.id] = index + 1 }
        return result
    }
    static func shareText(_ r: Record) -> String { r.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? r.title : r.title + "\n\n" + r.notes }
}

struct NotebookView: View {
    @EnvironmentObject private var store: Store
    let workspace: Workspace
    @State private var query = ""
    @State private var creating: NewNote?
    @State private var deleting: Record?
    struct NewNote: Identifiable, Hashable { let id = UUID() }
    var body: some View {
        let all = Notebook.notes(store.records, workspace)
        let numbers = Notebook.numbers(all)
        let shown = all.filter { query.isEmpty || ($0.title + " " + $0.notes).localizedCaseInsensitiveContains(query) }.sorted { $0.created > $1.created }
        List {
            if shown.isEmpty {
                EmptyViewCard(title: query.isEmpty ? "Notatnik jest pusty" : "Brak notatek dla „\(query)”", text: query.isEmpty ? "Zapisz pierwszą notatkę: tytuł i opis. Notatki synchronizują się z komputerem." : "Zmień wyszukiwane słowo.")
                    .listRowBackground(Color.clear)
            }
            ForEach(shown) { note in
                NavigationLink { NoteEditorView(initial: note, number: numbers[note.id] ?? 0) } label: { NotebookRow(note: note, number: numbers[note.id] ?? 0, workspace: workspace) }
                    .listRowBackground(GlassRowBackground())
                    // Przesunięcie w lewo — usuń, w prawo — udostępnij (jak w pozostałych listach).
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(role: .destructive) { deleting = note } label: { Label("Usuń", systemImage: "trash") }
                    }
                    .swipeActions(edge: .leading, allowsFullSwipe: true) {
                        ShareLink(item: Notebook.shareText(note)) { Label("Udostępnij", systemImage: "square.and.arrow.up") }.tint(.blue)
                    }
            }
        }
        .scrollContentBackground(.hidden)
        .background(EVBackground(workspace: workspace))
        .searchable(text: $query, prompt: "Szukaj w notatkach")
        .confirmationDialog("Usunąć notatkę „\(deleting?.title ?? "")”?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
            Button("Usuń", role: .destructive) { if let note = deleting { store.delete(note) }; deleting = nil }
            Button("Anuluj", role: .cancel) { deleting = nil }
        } message: { Text("Notatka zniknie też na komputerze po synchronizacji.") }
        .navigationTitle("Notatnik")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { creating = NewNote() } label: { Label("Nowa notatka", systemImage: "square.and.pencil") }
                    .accessibilityIdentifier("note-new")
            }
        }
        .navigationDestination(item: $creating) { _ in NoteEditorView(initial: newNote(), number: all.count + 1) }
    }
    private func newNote() -> Record { var r = Record(); r.workspace = workspace; r.kind = .note; return r }
}

private struct NotebookRow: View {
    let note: Record; let number: Int; let workspace: Workspace
    var body: some View {
        HStack(spacing: 14) {
            Text("\(number)").font(BrandFont.headline.monospacedDigit()).foregroundStyle(workspace.readableAccent)
                .frame(minWidth: 36, minHeight: 36).padding(.horizontal, 2)
                .background(Circle().fill(workspace.color.opacity(0.14)))
                .overlay(Circle().stroke(workspace.color.opacity(0.5), lineWidth: 1))
                .accessibilityLabel("Notatka \(number)")
            VStack(alignment: .leading, spacing: 3) {
                Text(note.title.isEmpty ? "Bez tytułu" : note.title).font(BrandFont.headline).lineLimit(1)
                if let line = note.notes.split(separator: "\n").map({ $0.trimmingCharacters(in: .whitespaces) }).first(where: { !$0.isEmpty }) {
                    Text(line).font(BrandFont.subheadline).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            Text(note.created.formatted(.dateTime.day().month(.abbreviated).locale(Locale(identifier: "pl_PL")))).font(BrandFont.caption).foregroundStyle(.secondary)
        }.padding(.vertical, 4)
    }
}

struct NoteEditorView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    let initial: Record; let number: Int
    @State private var title: String
    @State private var text: String
    @State private var savedID: UUID?
    @State private var confirmDelete = false
    @State private var deleted = false
    @FocusState private var focus: Field?
    enum Field { case title, body }
    init(initial: Record, number: Int) {
        self.initial = initial; self.number = number
        _title = State(initialValue: initial.title); _text = State(initialValue: initial.notes)
    }
    private var current: Record? { store.record(savedID ?? initial.id) }
    private var accent: Color { initial.workspace.color }
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text("\(number)").font(BrandFont.headline.monospacedDigit()).foregroundStyle(.white)
                    .frame(width: 36, height: 36).background(Circle().fill(.white.opacity(0.16))).overlay(Circle().stroke(.white.opacity(0.5)))
                TextField("Tytuł notatki", text: $title, prompt: Text("Tytuł notatki").foregroundStyle(.white.opacity(0.7)))
                    .font(BrandFont.title2.bold()).foregroundStyle(.white).focused($focus, equals: .title).submitLabel(.next)
                    .onSubmit { focus = .body }.accessibilityIdentifier("note-title")
            }
            .padding(.horizontal, 18).padding(.vertical, 14)
            .background(LinearGradient(colors: initial.workspace.heroColors, startPoint: .topLeading, endPoint: .bottomTrailing))
            ZStack(alignment: .topLeading) {
                RuledPaper(accent: accent)
                if text.isEmpty { Text("Opis…").font(BrandFont.fixed(18)).foregroundStyle(.secondary).padding(.leading, 54).padding(.top, 8).allowsHitTesting(false) }
                TextEditor(text: $text)
                    .font(BrandFont.fixed(18)).lineSpacing(RuledPaper.spacing - 22)
                    .scrollContentBackground(.hidden).padding(.leading, 48).padding(.trailing, 10)
                    .focused($focus, equals: .body).accessibilityIdentifier("note-body")
            }
            .overlay(alignment: .bottomTrailing) { DictationButton(text: $text, accent: accent).padding(16) }
        }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(.white.opacity(0.08)))
        .padding(12)
        .background(EVBackground(workspace: initial.workspace))
        .navigationTitle("Notatka").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                if current != nil {
                    ShareLink(item: Notebook.shareText(current!)) { Label("Udostępnij", systemImage: "square.and.arrow.up") }.accessibilityIdentifier("note-share")
                    Menu {
                        Button { save(); if let r = current, let url = mailURL(r) { openURL(url) } } label: { Label("Wyślij e-mailem", systemImage: "envelope") }
                        Button(role: .destructive) { confirmDelete = true } label: { Label("Usuń notatkę", systemImage: "trash") }
                    } label: { Label("Więcej", systemImage: "ellipsis.circle") }
                }
                Button("Zapisz") { save() }.bold().accessibilityIdentifier("note-save")
            }
            ToolbarItemGroup(placement: .keyboard) { Spacer(); Button("Gotowe") { focus = nil; save() } }
        }
        .confirmationDialog("Usunąć tę notatkę?", isPresented: $confirmDelete, titleVisibility: .visible) {
            // Najpierw blokada zapisu: zamknięcie ekranu (onDisappear) nie może odtworzyć usuniętej notatki.
            Button("Usuń", role: .destructive) { deleted = true; if let r = current { store.delete(r) }; dismiss() }
        }
        .onAppear { if initial.title.isEmpty && store.record(initial.id) == nil { focus = .title } }
        .onDisappear { save() }
    }
    private func mailURL(_ r: Record) -> URL? {
        var c = URLComponents(); c.scheme = "mailto"; c.path = ""
        c.queryItems = [URLQueryItem(name: "subject", value: r.title), URLQueryItem(name: "body", value: r.notes)]
        return c.url
    }
    /// Zapis przy „Zapisz”, „Gotowe” i wyjściu z ekranu. Pusta nowa notatka nie jest tworzona.
    private func save() {
        guard !deleted else { return }
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if let existing = current {
            guard existing.title != cleanTitle || existing.notes != text else { return }
            var next = existing; next.title = cleanTitle.isEmpty ? existing.title : cleanTitle; next.notes = text
            store.saveEdited(next, original: existing)
        } else {
            guard !cleanTitle.isEmpty else { return }
            var r = initial; r.title = cleanTitle; r.notes = text
            if store.save(r) { savedID = r.id }
        }
    }
}

/// Kartka w linie: margines w kolorze przestrzeni i poziome linie co RuledPaper.spacing.
struct RuledPaper: View {
    static let spacing: CGFloat = 32
    let accent: Color
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        Canvas { context, size in
            let rule = scheme == .dark ? Color.white.opacity(0.09) : Color(red: 0.84, green: 0.88, blue: 0.93)
            var y: CGFloat = 38
            while y < size.height { context.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 1)), with: .color(rule)); y += Self.spacing }
            context.fill(Path(CGRect(x: 40, y: 0, width: 2, height: size.height)), with: .color(accent.opacity(0.5)))
        }
        .background(scheme == .dark ? Color(red: 0.07, green: 0.14, blue: 0.22) : Color.white)
        .accessibilityHidden(true)
    }
}

/// Tło całej aplikacji: oryginalny granat (lub jasne tło) z miękkimi plamami koloru przestrzeni — bez neonu.
struct EVBackground: View {
    let workspace: Workspace
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        ZStack {
            (scheme == .dark ? Color(red: 0.043, green: 0.094, blue: 0.157) : Color(red: 0.945, green: 0.957, blue: 0.973))
            RadialGradient(colors: [workspace.color.opacity(scheme == .dark ? 0.16 : 0.14), .clear], center: .topLeading, startRadius: 0, endRadius: 520)
            RadialGradient(colors: [(workspace == .home ? Workspace.work.color : Workspace.home.color).opacity(0.08), .clear], center: .bottomTrailing, startRadius: 0, endRadius: 520)
        }.ignoresSafeArea()
    }
}

/// Tło wiersza listy jako „szkło”.
struct GlassRowBackground: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        Rectangle().fill(.ultraThinMaterial)
            .overlay(Rectangle().fill(scheme == .dark ? Color(red: 0.07, green: 0.14, blue: 0.22).opacity(0.55) : Color.white.opacity(0.55)))
    }
}

extension Workspace {
    /// Gradient pasa głównego i paska tytułu notatki — oryginalne barwy EV app przyciemnione dla czytelnej białej czcionki.
    var heroColors: [Color] {
        self == .home
            ? [Color(red: 0.086, green: 0.196, blue: 0.42), Color(red: 0.165, green: 0.337, blue: 0.678), Color(red: 0.302, green: 0.498, blue: 0.878)]
            : [Color(red: 0.055, green: 0.231, blue: 0.161), Color(red: 0.106, green: 0.388, blue: 0.278), Color(red: 0.192, green: 0.584, blue: 0.42)]
    }
}

/// Pulpit: pas główny z liczbą otwartych spraw, chipami i pierścieniem postępu.
struct DashboardHero: View {
    let workspace: Workspace; let open: Int; let upcoming: Int; let overdue: Int; let percent: Int
    private var live: Color { workspace == .home ? Color(red: 0.50, green: 0.66, blue: 1.0) : Color(red: 0.37, green: 0.83, blue: 0.61) }
    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 8) {
                Text(Date().formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Locale(identifier: "pl_PL"))).capitalized)
                    .font(BrandFont.subheadline).foregroundStyle(Color(red: 0.62, green: 0.71, blue: 0.80))
                Text("\(open)").font(BrandFont.number(72, .bold)).foregroundStyle(.white)
                    .shadow(color: workspace.color.opacity(0.55), radius: 18).padding(.bottom, -8)
                Text(Self.plural(open) + (workspace == .home ? " w Domu" : " w Pracy")).font(BrandFont.headline).foregroundStyle(.white.opacity(0.92)).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 6) {
                    chip("\(upcoming)", "w 7 dni", alert: false)
                    chip("\(overdue)", "po terminie", alert: overdue > 0)
                }
            }
            .padding(.leading, 6)
            .overlay(alignment: .leading) { RoundedRectangle(cornerRadius: 2).fill(LinearGradient(colors: [live, workspace.color.opacity(0.15)], startPoint: .top, endPoint: .bottom)).frame(width: 3).offset(x: -18) }
            Spacer(minLength: 0)
            GaugeMeter(percent: percent, live: live).frame(width: 132, height: 124)
        }
        .padding(18).padding(.leading, 4)
        .background(
            ZStack {
                LinearGradient(colors: [Color(red: 0.06, green: 0.13, blue: 0.21), Color(red: 0.04, green: 0.09, blue: 0.16), Color(red: 0.03, green: 0.06, blue: 0.12)], startPoint: .topLeading, endPoint: .bottomTrailing)
                RadialGradient(colors: [workspace.color.opacity(0.38), .clear], center: UnitPoint(x: 0.85, y: 0.45), startRadius: 0, endRadius: 170)
                BlueprintGrid(spacing: 20).opacity(0.9)
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(workspace.color.opacity(0.4)))
        .accessibilityIdentifier("dashboard-hero")
    }
    static func plural(_ n: Int) -> String {
        if n == 1 { return "otwarta sprawa" }
        let d = n % 10, h = n % 100
        return (2...4).contains(d) && !(12...14).contains(h) ? "otwarte sprawy" : "otwartych spraw"
    }
    private func chip(_ value: String, _ label: String, alert: Bool) -> some View {
        HStack(spacing: 4) { Text(value).font(BrandFont.subheadline.bold()); Text(label).font(BrandFont.caption) }
            .foregroundStyle(.white).padding(.horizontal, 10).padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 9).fill(alert ? Color(red: 0.94, green: 0.44, blue: 0.48).opacity(0.22) : Color.white.opacity(0.06)))
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(alert ? Color(red: 0.94, green: 0.44, blue: 0.48).opacity(0.6) : Color.white.opacity(0.16)))
    }
}

/// Kalka techniczna: delikatna siatka jak na rysunku instalacji.
struct BlueprintGrid: View {
    var spacing: CGFloat = 24
    var body: some View {
        Canvas { context, size in
            var path = Path()
            var x: CGFloat = 0
            while x < size.width { path.move(to: CGPoint(x: x, y: 0)); path.addLine(to: CGPoint(x: x, y: size.height)); x += spacing }
            var y: CGFloat = 0
            while y < size.height { path.move(to: CGPoint(x: 0, y: y)); path.addLine(to: CGPoint(x: size.width, y: y)); y += spacing }
            context.stroke(path, with: .color(Color(red: 0.55, green: 0.70, blue: 0.96).opacity(0.07)), lineWidth: 1)
        }
        .mask(LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing))
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// Miernik wskazówkowy (jak woltomierz): łuk 240°, podziałka co 10%, wskazówka wychyla się raz przy pokazaniu.
struct GaugeMeter: View {
    let percent: Int
    let live: Color
    @State private var shown: Double = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height / 0.84)
            let r = side * 0.39
            let center = CGPoint(x: geo.size.width / 2, y: side * 0.5)
            ZStack {
                arc(center: center, r: r, to: 1).stroke(Color.white.opacity(0.09), style: StrokeStyle(lineWidth: side * 0.05, lineCap: .round))
                arc(center: center, r: r, to: shown / 100).stroke(live, style: StrokeStyle(lineWidth: side * 0.05, lineCap: .round)).shadow(color: live.opacity(0.7), radius: 5)
                ticks(center: center, r: r * 0.86, side: side)
                needle(center: center, length: r * 0.92, angle: -120 + 240 * shown / 100)
                Circle().fill(Color(red: 0.04, green: 0.09, blue: 0.16)).overlay(Circle().stroke(.white, lineWidth: 1.6)).frame(width: side * 0.07, height: side * 0.07).position(center)
                Circle().fill(live).frame(width: side * 0.025, height: side * 0.025).position(center)
                VStack(spacing: -2) {
                    HStack(alignment: .firstTextBaseline, spacing: 1) {
                        Text("\(percent)").font(BrandFont.number(side * 0.24, .bold))
                        Text("%").font(BrandFont.number(side * 0.12, .bold)).foregroundStyle(.white.opacity(0.8))
                    }.foregroundStyle(.white)
                    Text("wykonano").font(BrandFont.caption2).foregroundStyle(Color(red: 0.62, green: 0.71, blue: 0.80))
                }.position(x: center.x, y: center.y + r * 0.78)
            }
        }
        .accessibilityElement(children: .ignore).accessibilityLabel("Wykonano \(percent) procent")
        .onAppear {
            if reduceMotion { shown = Double(percent) } else { shown = 0; withAnimation(.spring(response: 1.1, dampingFraction: 0.72).delay(0.15)) { shown = Double(percent) } }
        }
        .onChange(of: percent) { _, value in withAnimation(.easeOut(duration: 0.6)) { shown = Double(value) } }
    }
    private func point(_ center: CGPoint, _ r: CGFloat, _ degrees: Double) -> CGPoint {
        let t = degrees * .pi / 180
        return CGPoint(x: center.x + r * CGFloat(sin(t)), y: center.y - r * CGFloat(cos(t)))
    }
    private func arc(center: CGPoint, r: CGFloat, to fraction: Double) -> Path {
        Path { p in p.addArc(center: center, radius: r, startAngle: .degrees(-210), endAngle: .degrees(-210 + 240 * max(0.001, min(1, fraction))), clockwise: false) }
    }
    private func ticks(center: CGPoint, r: CGFloat, side: CGFloat) -> some View {
        Path { p in
            for i in 0...20 {
                let a = -120 + Double(i) * 12
                p.move(to: point(center, r - (i % 2 == 0 ? side * 0.06 : side * 0.035), a)); p.addLine(to: point(center, r, a))
            }
        }.stroke(Color(red: 0.75, green: 0.84, blue: 0.96).opacity(0.45), lineWidth: 1.2)
    }
    private func needle(center: CGPoint, length: CGFloat, angle: Double) -> some View {
        Path { p in
            p.move(to: point(center, 3, angle - 90)); p.addLine(to: point(center, length, angle)); p.addLine(to: point(center, 3, angle + 90)); p.closeSubpath()
        }.fill(Color.white).shadow(color: .white.opacity(0.6), radius: 3)
    }
}

/// Pasek bieżącego tygodnia z kropką w dniach z terminem.
struct WeekStrip: View {
    let workspace: Workspace; let dates: [Date]
    var body: some View {
        let calendar = Calendar.current, today = calendar.startOfDay(for: Date())
        let monday = calendar.date(byAdding: .day, value: -((calendar.component(.weekday, from: today) + 5) % 7), to: today) ?? today
        HStack(spacing: 6) {
            ForEach(0..<7, id: \.self) { i in
                let day = calendar.date(byAdding: .day, value: i, to: monday) ?? today
                let isToday = calendar.isDate(day, inSameDayAs: today)
                let has = dates.contains { calendar.isDate($0, inSameDayAs: day) }
                VStack(spacing: 2) {
                    Text(day.formatted(.dateTime.weekday(.abbreviated).locale(Locale(identifier: "pl_PL")))).font(BrandFont.caption2)
                    Text("\(calendar.component(.day, from: day))").font(BrandFont.headline)
                    Circle().fill(has ? (isToday ? Color.black.opacity(0.7) : workspace.color) : .clear).frame(width: 5, height: 5)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 7)
                .foregroundStyle(isToday ? Color.black.opacity(0.85) : Color.primary)
                .background(RoundedRectangle(cornerRadius: 12).fill(isToday ? workspace.color : Color.primary.opacity(0.05)))
            }
        }.accessibilityElement(children: .combine).accessibilityLabel("Bieżący tydzień")
    }
}
