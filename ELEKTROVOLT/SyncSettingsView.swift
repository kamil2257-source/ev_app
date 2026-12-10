import SwiftUI

struct SyncSettingsView: View {
    @EnvironmentObject private var sync: CloudSync
    @State private var email = ""
    @State private var password = ""
    var body: some View {
        Form {
            Section {
                Label("iPhone i Windows", systemImage: "arrow.triangle.2.circlepath.icloud").font(BrandFont.headline)
                Text("Zaloguj się tym samym kontem na obu urządzeniach. Zadania, podzadania, notatki, zdjęcia i pozostałe wpisy będą się synchronizować.").font(BrandFont.subheadline)
            }
            if sync.connected {
                Section("Twoje konto") {
                    LabeledContent("E-mail", value: sync.email)
                    if let date = sync.lastSync { LabeledContent("Ostatnia synchronizacja", value: date.formatted(date: .abbreviated, time: .shortened)) }
                    Button("Synchronizuj teraz") { Task { await sync.synchronize() } }.disabled(sync.busy)
                    Button("Wyloguj / wyłącz synchronizację", role: .destructive) { sync.logout() }.disabled(sync.busy)
                }
            } else {
                Section {
                    TextField("Adres e-mail", text: $email).textContentType(.username).keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled()
                    SecureField("Hasło do EV app (min. 8 znaków)", text: $password).textContentType(.password)
                    Button("Zaloguj") { Task { await sync.login(email: email, password: password, signup: false); if sync.connected { password = "" } } }.disabled(sync.busy)
                    Button("Załóż konto") { Task { await sync.login(email: email, password: password, signup: true); if sync.connected { password = "" } } }.disabled(sync.busy)
                } header: {
                    Text("Włącz synchronizację")
                } footer: { Text("Pierwszy raz? Załóż konto, potwierdź adres e-mail i zaloguj się. Potem użyj tych samych danych w programie Windows.") }
            }
            Section {
                if sync.busy { ProgressView("Synchronizowanie…") }
                Text(sync.message).font(BrandFont.subheadline)
            }
            Section {
                Text("Możesz pracować bez internetu. Zmiany połączą się po odzyskaniu połączenia. Na iPhonie otwórz aplikację, aby pobrać aktualizacje. Usunięcia również przenoszą się między urządzeniami.").font(BrandFont.footnote).foregroundStyle(.secondary)
            }
        }.navigationTitle("Synchronizacja").navigationBarTitleDisplayMode(.inline)
    }
}
