import SwiftUI
import WidgetKit

struct WidgetSettingsView: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var cloud: CloudSync
    @State private var code = ""
    @State private var busy = false
    @State private var message: String?
    var body: some View {
        List {
            Section("Lista zadań") {
                Text(store.widgetStatus).font(BrandFont.subheadline)
                Button("Odśwież widżet") { store.publishWidget(); message = "Zlecono odświeżenie. iPhone ustala czas aktualizacji widżetu." }
            }
            Section("Połączenie przez synchronizację") {
                Text("Jeśli podpis nie udostępnia wspólnych danych, widżet może korzystać z połączenia przez kod. Ta metoda wymaga aktywacji po stronie serwera, włączonej synchronizacji i internetu.").font(BrandFont.footnote)
                if !cloud.connected {
                    NavigationLink { SyncSettingsView() } label: { Label("Zaloguj się do synchronizacji", systemImage: "arrow.triangle.2.circlepath.icloud") }
                }
                Button(code.isEmpty ? "Utwórz kod połączenia" : "Utwórz nowy kod") {
                    Task {
                        busy = true; defer { busy = false }
                        do { code = try await cloud.createWidgetCode(); message = nil }
                        catch { message = error.localizedDescription }
                    }
                }.disabled(!cloud.connected || busy)
                if !code.isEmpty {
                    Text(code).font(BrandFont.footnote).textSelection(.enabled)
                    Button("Kopiuj kod") { UIPasteboard.general.string = code; message = "Skopiowano. Wklej kod w ustawieniach widżetu." }
                }
                Text("1. Skopiuj kod.\n2. Przytrzymaj widżet na ekranie i wybierz Edytuj widżet.\n3. Wklej kod w pole Kod połączenia.\n4. Wybierz Dom i Praca i zamknij edycję.").font(BrandFont.footnote)
                Text("Kod pozwala tylko wyświetlać tytuły zadań i terminy. Nie udostępnia notatek ani zdjęć. Nie wysyłaj go innym osobom. Nowy kod zastępuje poprzedni; jest ważny przez rok.").font(BrandFont.footnote).foregroundStyle(.secondary)
                Button("Odłącz widżety połączone kodem", role: .destructive) {
                    Task {
                        busy = true; defer { busy = false }
                        do {
                            try await cloud.revokeWidgetCode(); code = ""
                            WidgetCenter.shared.reloadTimelines(ofKind: "ELEKTROVOLT.Today")
                            message = "Kod został wyłączony. Widżety usuną pobraną listę przy kolejnym połączeniu z internetem."
                        } catch { message = error.localizedDescription }
                    }
                }.disabled(!cloud.connected || busy)
            }
            if busy { Section { ProgressView("Łączenie…") } }
            if let message { Section { Text(message).font(BrandFont.footnote) } }
        }.navigationTitle("Widżet zadań").onAppear { store.publishWidget() }
    }
}
