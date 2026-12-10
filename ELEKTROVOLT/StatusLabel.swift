import SwiftUI

/// Status zadania lub usterki: kolor + etykieta (czytelne w obu motywach).
struct StatusLabel: View {
    let entry: Record
    @Environment(\.colorScheme) private var scheme
    private var text: String {
        switch entry.taskStatus { case "done": return "Wykonane"; case "progress": return "W toku"; case "blocked": return "Zablokowane"; default: return "Do zrobienia" }
    }
    private var color: Color {
        let dark = scheme == .dark
        switch entry.taskStatus {
        case "done": return dark ? Color(red: 0.51, green: 0.84, blue: 0.70) : Color(red: 0.11, green: 0.48, blue: 0.30)
        case "progress": return dark ? Color(red: 0.96, green: 0.72, blue: 0.36) : Color(red: 0.54, green: 0.33, blue: 0.0)
        case "blocked": return dark ? Color(red: 0.98, green: 0.55, blue: 0.60) : Color(red: 0.69, green: 0.13, blue: 0.18)
        default: return entry.workspace.readableAccent
        }
    }
    var body: some View {
        Text(text).font(BrandFont.caption.bold()).foregroundStyle(color)
            .padding(.horizontal, 8).padding(.vertical, 2)
            .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(color.opacity(0.6), lineWidth: 1))
            .accessibilityLabel("Status: " + text)
    }
}

/// Praca → Historia prac: zakończone prace według daty wykonania.
struct HistoryOfWorkView: View {
    @EnvironmentObject private var store: Store
    let workspace: Workspace
    @State private var query = ""
    /// Wykonane zadania (z możliwością przywrócenia) oraz samodzielne wpisy „Wykonana praca”, bez kopii zakończonych zadań.
    static func items(_ records: [Record], workspace: Workspace) -> [Record] {
        let scoped = records.filter { $0.workspace == workspace && $0.workHours == nil && !$0.isHomeModuleRecord }
        let copies = Set(scoped.filter { $0.isAction && $0.done }.compactMap(\.historyID))
        return scoped.filter { ($0.isAction && $0.done) || ($0.kind == .work && !copies.contains($0.id)) }
    }
    /// Data wykonania: kopia w historii prac powstaje w chwili zakończenia zadania.
    private func finished(_ r: Record) -> Date {
        if let copy = r.historyID.flatMap({ store.record($0) }) { return copy.date }
        return r.kind == .work ? r.date : r.created
    }
    var body: some View {
        let rows = Self.items(store.records, workspace: workspace).filter { query.isEmpty || ($0.title + " " + $0.notes + " " + store.name($0.siteID)).localizedCaseInsensitiveContains(query) }
        let groups = Dictionary(grouping: rows) { r in r.siteID.flatMap { id in store.record(id) != nil ? id : nil } }
        let keys = groups.keys.sorted { a, b in
            switch (a, b) { case (.none, _): return false; case (_, .none): return true
            case let (.some(x), .some(y)): return store.name(x).localizedCompare(store.name(y)) == .orderedAscending }
        }
        List {
            if rows.isEmpty { EmptyViewCard(title: query.isEmpty ? "Brak wykonanych zadań" : "Brak wyników", text: "Zadania oznaczone jako wykonane trafią tutaj, pogrupowane według obiektu. Możesz je stąd przywrócić.") }
            ForEach(keys, id: \.self) { key in
                let list = (groups[key] ?? []).sorted { finished($0) > finished($1) }
                Section { ForEach(list) { entry in RecordLink(entry: entry) } } header: {
                    Label("\(key.map { store.name($0) } ?? "Bez obiektu") · \(list.count)", systemImage: key == nil ? "tray" : "building.2")
                }
            }
        }
        .scrollContentBackground(.hidden).background(EVBackground(workspace: workspace))
        .searchable(text: $query, prompt: "Szukaj w historii")
        .navigationTitle("Historia zadań")
    }
}
