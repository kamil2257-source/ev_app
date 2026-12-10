import SwiftUI

/// Wyszukiwarka wszystkiego (jak Ctrl+K w Windows): zadania, notatki, obiekty, urządzenia (model, numer seryjny),
/// usterki, wyceny, Manuals (także nazwy plików), finanse i lista zakupów — w obu przestrzeniach. Sejf nie jest przeszukiwany.
struct GlobalSearchView: View {
    @EnvironmentObject private var store: Store
    @State private var query = ""
    struct Hit: Identifiable { let record: Record; let group: String; var id: UUID { record.id } }
    static func group(_ r: Record) -> String? {
        if r.isVaultRecord || r.workHours != nil { return nil }
        switch r.evFields["entity"]?.stringValue ?? "" {
        case "workManual": return "Manuals"
        case "homeFinance", "homePayment": return "Finanse"
        case "homeShopping": return "Lista zakupów"
        case "": break
        default: return nil
        }
        switch r.kind {
        case .task, .inspection: return "Zadania"
        case .note: return "Notatki"
        case .site: return "Obiekty"
        case .device: return "Urządzenia"
        case .issue: return "Usterki"
        case .estimate: return "Wyceny"
        case .work: return "Wykonane prace"
        case .folder: return "Foldery robót"
        }
    }
    static let order = ["Zadania", "Obiekty", "Urządzenia", "Usterki", "Notatki", "Manuals", "Wyceny", "Wykonane prace", "Foldery robót", "Finanse", "Lista zakupów"]
    static func text(_ r: Record) -> String {
        var parts = [r.title, IPAddressPlan.split(r.notes).body, r.important, r.address, r.model, r.serial, r.industry]
        parts += r.checkpoints.map(\.title) + r.attachments.map(\.name) + r.costs.map(\.title)
        for key in ["manufacturer", "manualCategory", "financeCategory", "category"] { if let v = r.evFields[key]?.stringValue { parts.append(v) } }
        parts += IPAddressPlan.split(r.notes).devices.flatMap { [$0.name, $0.address] }
        return parts.joined(separator: " ")
    }
    private var hits: [Hit] {
        let words = query.split(separator: " ").map(String.init).filter { !$0.isEmpty }
        guard !words.isEmpty else { return [] }
        return store.records.compactMap { r in
            guard let g = Self.group(r) else { return nil }
            let t = Self.text(r)
            return words.allSatisfy { t.localizedStandardContains($0) } ? Hit(record: r, group: g) : nil
        }
    }
    var body: some View {
        let found = hits
        List {
            if query.isEmpty {
                EmptyViewCard(title: "Szukaj wszędzie", text: "Wpisz nazwę, adres, numer seryjny, model, adres IP lub nazwę pliku. Przeszukuję Dom i Pracę.").listRowBackground(Color.clear)
            } else if found.isEmpty {
                EmptyViewCard(title: "Brak wyników dla „\(query)”", text: "Spróbuj krótszego słowa lub innej pisowni.").listRowBackground(Color.clear)
            }
            ForEach(Self.order, id: \.self) { group in
                let items = found.filter { $0.group == group }
                if !items.isEmpty {
                    Section("\(group) · \(items.count)") {
                        ForEach(items.prefix(30)) { hit in
                            NavigationLink { destination(hit) } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: hit.record.displayIcon).foregroundStyle(hit.record.workspace.readableAccent).frame(width: 28)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(hit.record.title).font(BrandFont.headline).lineLimit(2)
                                        Text(subtitle(hit.record)).font(BrandFont.caption).foregroundStyle(.secondary).lineLimit(1)
                                    }
                                }
                            }.listRowBackground(GlassRowBackground())
                        }
                    }
                }
            }
        }
        .scrollContentBackground(.hidden).background(EVBackground(workspace: .work))
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Szukaj: zadanie, obiekt, SN, IP, plik…")
        .navigationTitle("Szukaj wszędzie")
    }
    private func subtitle(_ r: Record) -> String {
        var parts = [r.workspace.rawValue]
        if r.siteID != nil { parts.append(store.name(r.siteID)) }
        if !r.serial.isEmpty { parts.append("SN " + r.serial) }
        if !r.address.isEmpty { parts.append(r.address) }
        return parts.joined(separator: " · ")
    }
    @ViewBuilder private func destination(_ hit: Hit) -> some View {
        switch hit.group {
        case "Manuals": ManualDetailView(id: hit.record.id)
        case "Finanse": HomeFinanceView()
        case "Lista zakupów": ShoppingListView()
        default: DetailView(id: hit.record.id)
        }
    }
}
