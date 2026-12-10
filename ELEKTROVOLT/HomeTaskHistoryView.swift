import SwiftUI

struct HomeTaskHistoryView: View {
    @EnvironmentObject private var store: Store
    @State private var query = ""
    var body: some View {
        List {
            let records = HomeTaskHistory.records(store.records).filter { query.isEmpty || ($0.title + " " + $0.notes).localizedCaseInsensitiveContains(query) }
            if records.isEmpty { EmptyViewCard(title: "Brak zakończonych zadań", text: "Wykonane zadania domowe pojawią się tutaj.") }
            ForEach(records) { entry in
                // Pole wykonania przywraca zadanie na listę (jak w Pracy).
                RecordLink(entry: entry)
            }
        }.navigationTitle("Historia zadań").searchable(text: $query, prompt: "Szukaj zadania")
    }
}
