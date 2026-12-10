import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @AppStorage("ev-light-mode") private var lightMode = false
    @EnvironmentObject private var store: Store
    @State private var share: SharedFile?
    @State private var backupFolderPicker = false
    @State private var backupInfo = false
    @State private var backupFrequency = Store.backupFrequency
    @State private var importing = false
    @State private var candidate: URL?
    @State private var restoreConfirmation = false
    var body: some View {
        List {
            Toggle("Tryb jasny", isOn: $lightMode)
            Section("iPhone i Windows") {
                NavigationLink { SyncSettingsView() } label: { Label("Synchronizacja", systemImage: "arrow.triangle.2.circlepath.icloud") }
            }
            Section("Widżet zadań") {
                NavigationLink { WidgetSettingsView() } label: { Label("Połącz i odśwież widżet", systemImage: "rectangle.on.rectangle") }
            }
            Section("Powiadomienia") {
                Button("Zezwól na powiadomienia") { Task { await store.requestNotifications() } }
                Link("Ustawienia iPhone’a", destination: URL(string: UIApplication.openSettingsURLString)!)

            }
            Section {
                Button { backupFolderPicker = true } label: { Label(UserDefaults.standard.data(forKey: "ev-weekly-folder") == nil ? "Wybierz folder ev_app_backup na Dysku Google" : "Zmień folder kopii", systemImage: "folder.badge.plus") }
                Picker("Kopia automatyczna", selection: $backupFrequency) { Text("Codziennie").tag("daily"); Text("Co tydzień").tag("weekly"); Text("Tylko ręcznie").tag("off") }
                Button { do { try store.backupNow(); backupInfo.toggle(); store.error = "Kopia zapisana w ev_app_backup na Dysku Google." } catch { store.error = error.localizedDescription } } label: { Label("Zrób kopię teraz", systemImage: "icloud.and.arrow.up") }
                    .disabled(UserDefaults.standard.data(forKey: "ev-weekly-folder") == nil)
                if let last = UserDefaults.standard.object(forKey: "ev-weekly-last") as? Date { LabeledContent("Ostatnia kopia", value: last.formatted(date: .abbreviated, time: .shortened)) }
                if let error = UserDefaults.standard.string(forKey: "ev-weekly-error") { Text("Kopia wymaga uwagi: " + error).foregroundStyle(.red) }
            } header: { Text("Kopia na Dysk Google") } footer: {
                Text("W aplikacji Pliki otwórz Dysk Google, utwórz folder ev_app_backup i wybierz go tutaj (potrzebna aplikacja Dysk Google). Kopia danych, zdjęć i załączników powstaje automatycznie przy otwarciu EV app. Zachowujemy 14 ostatnich kopii z tego iPhone’a.")
            }
            Section("Kopie zapasowe w pliku") {
                Button { do { share = SharedFile(url: try store.makeBackup()) } catch { store.error = error.localizedDescription } } label: { Label("Zapisz kopię danych i zdjęć", systemImage: "externaldrive.badge.plus") }
                Button { importing = true } label: { Label("Przywróć kopię danych i zdjęć", systemImage: "arrow.counterclockwise") }
                Text("Zapisz kopię do Plików lub na komputer. Przywrócenie zastępuje bieżące dane.").font(BrandFont.footnote).foregroundStyle(.secondary)
            }
            Section("Raport") {
                Button { do { share = SharedFile(url: try PDFReport.make(store.records.filter { !$0.isHomeModuleRecord }, store: store)) } catch { store.error = error.localizedDescription } } label: { Label("Eksportuj wszystkie wpisy do PDF", systemImage: "doc.richtext") }.disabled(store.records.isEmpty)
            }
            Section("Aplikacja") {
                HStack { Image("BrandLogo").resizable().scaledToFit().frame(width: 70, height: 70); Text("EV app").font(BrandFont.title2.bold()) }.accessibilityLabel("EV app")
                LabeledContent("Wersja", value: AppRelease.name)
                LabeledContent("Numer kompilacji", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—")
            }

        }.navigationTitle("Ustawienia")
            .onChange(of: backupFrequency) { _, value in Store.backupFrequency = value }
            .fileImporter(isPresented: $backupFolderPicker, allowedContentTypes: [.folder]) { result in
                do { try store.configureWeeklyBackup(result.get()) } catch { store.error = error.localizedDescription }
            }
            .sheet(item: $share) { ShareSheet(items: [$0.url]) }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.json, UTType(filenameExtension: "evbackup") ?? .data]) { result in
                switch result { case .success(let url): candidate = url; restoreConfirmation = true; case .failure(let error): store.error = error.localizedDescription }
            }
            .confirmationDialog("Zastąpić wszystkie bieżące dane kopią?", isPresented: $restoreConfirmation, titleVisibility: .visible) {
                Button("Przywróć kopię", role: .destructive) { guard let candidate else { return }; do { try store.restore(candidate) } catch { store.error = "Nie przywrócono kopii: \(error.localizedDescription)" }; self.candidate = nil }
                Button("Anuluj", role: .cancel) { candidate = nil }
            } message: { Text("Dotyczy wpisów i zdjęć w obu modułach: Dom i Praca. Przy włączonej synchronizacji zmiany trafią też na drugie urządzenie. Najpierw wykonaj aktualną kopię zapasową.") }
    }
}
