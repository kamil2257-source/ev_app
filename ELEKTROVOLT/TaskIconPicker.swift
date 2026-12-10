import SwiftUI

/// Pełny katalog ikon z wyszukiwarką — wspólny dla zadań, urządzeń, wycen i Manuals.
struct TaskIconPickerList: View {
    @Binding var selection: String?
    let workspace: Workspace
    let automaticTitle: String
    let automaticSymbol: String
    @State private var search = ""
    private func fold(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current).replacingOccurrences(of: "ł", with: "l")
    }
    var body: some View {
        List {
            Button { selection = nil } label: { choice(automaticTitle, symbol: automaticSymbol, selected: selection == nil) }
                .buttonStyle(.plain)
            ForEach(TaskIcons.pickerCategories(workspace: workspace), id: \.self) { category in
                let matching = TaskIcons.options.filter { option in
                    TaskIcons.pickerGroup(id: option.id, workspace: workspace, selected: selection) == category &&
                        (search.isEmpty || fold(option.title + " " + category).contains(fold(search)))
                }
                if !matching.isEmpty {
                    Section("\(category) · \(matching.count)") {
                        ForEach(matching) { option in
                            Button { selection = option.id } label: { choice(option.title, symbol: option.availableSymbol, selected: selection == option.id) }
                                .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .navigationTitle("Wybierz ikonę")
        .searchable(text: $search, prompt: workspace == .home ? "Szukaj: pranie, zakupy, ogród" : "Szukaj: PWP, LAN, antena, drukarka")
    }
    private func choice(_ title: String, symbol: String, selected: Bool) -> some View {
        HStack {
            Image(systemName: symbol).frame(width: 30).foregroundStyle(workspace.readableAccent)
            Text(title).foregroundStyle(.primary)
            Spacer()
            if selected { Image(systemName: "checkmark.circle.fill").foregroundStyle(workspace.readableAccent) }
        }.contentShape(Rectangle()).padding(.vertical, 5).accessibilityAddTraits(selected ? .isSelected : [])
    }
}
