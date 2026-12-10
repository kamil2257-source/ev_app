import SwiftUI

struct TaskChecklistEditor: View {
    @Binding var points: [Checkpoint]
    var body: some View {
        List {
            Section {
                Text("Wykonane: \(points.filter(\.done).count) z \(points.count)").font(BrandFont.subheadline).foregroundStyle(.secondary)
                ForEach($points) { $point in
                    HStack(alignment: .top, spacing: 12) {
                        Button { point.done.toggle() } label: {
                            Image(systemName: point.done ? "checkmark.circle.fill" : "circle")
                                .font(BrandFont.title2).foregroundStyle(point.done ? Workspace.work.readableAccent : Color.secondary)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(point.done ? "Oznacz podzadanie jako niewykonane" : "Oznacz podzadanie jako wykonane")
                        TextField("Treść podzadania", text: $point.title, axis: .vertical).lineLimit(1...4)
                    }.padding(.vertical, 5)
                }
                .onDelete { points.remove(atOffsets: $0) }
                .onMove { points.move(fromOffsets: $0, toOffset: $1) }
                Button { points.append(Checkpoint()) } label: { Label("Dodaj podzadanie", systemImage: "plus.circle.fill") }
            } footer: {
                Text("Zaznaczone punkty pozostają na liście. Wróć do formularza i wybierz Zapisz, aby zachować zmiany.")
            }
        }
        .navigationTitle("Checklista zadania")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { EditButton() }
    }
}
