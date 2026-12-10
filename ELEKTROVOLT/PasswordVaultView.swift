import SwiftUI
import CryptoKit
import LocalAuthentication

struct VaultEntry: Codable, Identifiable {
    var id = UUID()
    var title = ""; var url = ""; var login = ""; var password = ""; var category = "Inne"; var notes = ""
    enum CodingKeys: String, CodingKey { case title, url, login, password, category, notes }
}

struct PasswordVaultView: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var cloud: CloudSync
    @Environment(\.scenePhase) private var phase
    @EnvironmentObject private var screenGuard: VaultWindowGuard
    let isActive: Bool
    @State private var key: SymmetricKey?
    @State private var password = ""
    @State private var confirmation = ""
    @State private var recovery = ""
    @State private var pin = ""
    @State private var newPin = ""
    @State private var confirmPin = ""
    @State private var settingPin = false
    @State private var search = ""
    @State private var error: String?
    @State private var busy = false
    @State private var confirmReset = false
    @State private var recovering = false
    @State private var authenticating = false
    @State private var generation = 0
    @State private var pendingCreation: PendingVault?
    @State private var editing: EditableVaultEntry?
    @State private var viewing: EditableVaultEntry?
    @State private var pendingWebsite: URL?
    @State private var browserURL: URL?
    @State private var showAccessOptions = false
    @State private var attemptedFaceID = false
    @State private var faceContext: LAContext?
    @State private var pinStatus: PasswordVaultDevicePin.Status?
    @State private var faceEnrolled = false
    @State private var faceAvailable = false
    @State private var useFaceWithNewPin = false
    @State private var unlockedConfig: String?
    @State private var debugState = "idle"
    @AppStorage("ev-vault-face-wanted") private var faceWanted = true
    private var sensitive: Bool {
        key != nil || pendingCreation != nil || !password.isEmpty || !confirmation.isEmpty || !recovery.isEmpty || !pin.isEmpty
    }
    private var configs: [Record] { store.records.filter { $0.workspace == .home && $0.evFields["entity"]?.stringValue == "passwordVaultConfig" } }
    private var records: [Record] { store.records.filter { $0.workspace == .home && $0.evFields["entity"]?.stringValue == "passwordVaultEntry" } }
    private var configFingerprint: String { configs.map { $0.id.uuidString + ":" + ($0.evFields["vaultConfig"]?.stringValue ?? "") }.sorted().joined(separator: "|") }
    private func envelope(_ record: Record) throws -> PasswordVaultCrypto.Envelope {
        guard let value = record.evFields["vaultConfig"]?.stringValue, let data = value.data(using: .utf8) else { throw PasswordVaultCrypto.VaultError.invalid }
        return try JSONDecoder().decode(PasswordVaultCrypto.Envelope.self, from: data)
    }
    private func encode(_ value: PasswordVaultCrypto.Envelope) throws -> String {
        guard let text = String(data: try JSONEncoder().encode(value), encoding: .utf8) else { throw PasswordVaultCrypto.VaultError.invalid }; return text
    }
    var body: some View {
        List {
            if configs.count > 1 {
                Section("Konflikt sejfów") {
                    Text("Znaleziono \(configs.count) osobne sejfy — powstały na dwóch urządzeniach niezależnie. Nie da się ich odblokować razem.")
                    Text("Usuń sejf (usunięcie przejdzie też na Windows), potem utwórz nowy sejf tylko na jednym urządzeniu, poczekaj na synchronizację i odblokuj go na drugim tym samym hasłem.").font(BrandFont.caption).foregroundStyle(.secondary)
                    Button(role: .destructive) { confirmReset = true } label: { Label("Usuń sejf i utwórz nowy", systemImage: "trash") }.accessibilityIdentifier("vault-reset")
                }
            } else if let key {
                unlockedPanel(key)
            } else {
                lockedPanel
            }
            if let error { Section { Text(error).foregroundStyle(.red) } }
        }
        .scrollDismissesKeyboard(.interactively)
        .scrollContentBackground(.hidden).background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("Sejf haseł").navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Usunąć cały sejf i zacząć od nowa?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Usuń sejf na wszystkich urządzeniach", role: .destructive) {
                lock()
                let removed = store.resetVault()
                error = removed > 0 ? "Sejf usunięty (\(removed) wpisów). Utwórz nowy sejf tylko na jednym urządzeniu." : store.error
            }
            Button("Anuluj", role: .cancel) {}
        } message: { Text("Zostaną trwale usunięte wszystkie hasła, notatki i pliki w sejfie — na tym iPhonie i po synchronizacji na komputerze. Tego nie można cofnąć.") }
        .toolbar { ToolbarItemGroup(placement: .keyboard) { Spacer(); Button("Gotowe") { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) } } }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if key != nil {
                    Button { lock() } label: { Image(systemName: "lock.fill") }
                        .accessibilityLabel("Zablokuj sejf")
                }
            }
        }
        .privacySensitive()
        .onChange(of: isActive, initial: true) { _, selected in
            if selected {
                screenGuard.enter { event in
                    if event == .inactive && authenticating && key == nil { return }
                    lock()
                    if event == .background || event == .left { attemptedFaceID = false }
                }
                refreshAccess()
                attemptAutomaticFaceID()
            }
        }
        .onChange(of: phase) { _, value in
            if value == .active && isActive { refreshAccess(); attemptAutomaticFaceID() }
        }
        .onChange(of: configFingerprint) { _, _ in
            if key != nil && configFingerprint != unlockedConfig { lock() }
            if isActive { refreshAccess(); attemptAutomaticFaceID() }
        }
        .onChange(of: sensitive) { _, value in if isActive { screenGuard.setSensitive(value) } }
        .onChange(of: cloud.connected) { _, _ in if isActive { lock(); refreshAccess() } }
        .onChange(of: cloud.email) { _, _ in if isActive { lock(); refreshAccess() } }
        .onChange(of: showAccessOptions) { _, open in
            if !open { password = ""; confirmation = ""; recovery = ""; recovering = false }
        }
        .sheet(item: $pendingCreation, onDismiss: { if key != nil && pinStatus == nil { beginPinSetup() } }) { pending in
            NavigationStack { VStack(spacing: 18) {
                Text("Zapisz kod odzyskiwania poza aplikacją. Dzięki niemu odzyskasz sejf po utracie hasła głównego.")
                Text(pending.recovery).font(BrandFont.body).monospacedDigit().textSelection(.enabled)
                Button("Kopiuj kod") { VaultPasteboard.copy(pending.recovery) }
                Button("Zapisałem kod — utwórz sejf") { finishCreation(pending) }.buttonStyle(.borderedProminent)
                Button("Anuluj") { pendingCreation = nil }
            }.padding().navigationTitle("Kod odzyskiwania").interactiveDismissDisabled() }
        }
        .sheet(isPresented: $settingPin) {
            NavigationStack {
                Form {
                    Text("Ustaw czterocyfrowy PIN — nim (albo Face ID) otwierasz sejf na co dzień. Po 5 błędnych próbach PIN zostanie wyłączony i sejf otworzysz hasłem głównym.")
                    if let error { Text(error).foregroundStyle(.red) }
                    SecureField("PIN", text: $newPin).keyboardType(.numberPad)
                    SecureField("Powtórz PIN", text: $confirmPin).keyboardType(.numberPad)
                    if faceAvailable && !faceEnrolled {
                        Toggle("Otwieraj sejf przez Face ID", isOn: $useFaceWithNewPin)
                    }
                    Button(busy ? "Proszę czekać…" : "Zapisz PIN") { Task { await configurePin() } }
                        .disabled(busy || !PasswordVaultDevicePin.valid(newPin) || confirmPin != newPin)
                }
                .navigationTitle("PIN sejfu")
                .interactiveDismissDisabled()
                .toolbar { Button("Anuluj") {
                    if pinStatus == nil || pinStatus?.legacy == true { lock() }
                    else { settingPin = false; newPin = ""; confirmPin = "" }
                } }
            }
        }
        .sheet(item: $editing) { draft in VaultEntryEditor(initial: draft.entry) { item in saveEntry(item, original: draft.record) } }
        .sheet(item: $viewing, onDismiss: {
            defer { pendingWebsite = nil }
            if key != nil, isActive, screenGuard.canReveal { browserURL = pendingWebsite }
        }) { draft in VaultEntryDetails(entry: draft.entry, openWebsite: { url in
            pendingWebsite = url; viewing = nil
        }, edit: {
            let token = generation
            viewing = nil
            Task { try? await Task.sleep(for: .milliseconds(400)); if token == generation && key != nil && isActive && screenGuard.canReveal { editing = draft } }
        }, delete: { if let record = draft.record { store.delete(record) }; viewing = nil }) }
    }
    @ViewBuilder private func unlockedPanel(_ key: SymmetricKey) -> some View {
        Section {
            Button { touch(); editing = EditableVaultEntry(record: nil, entry: VaultEntry()) } label: { Label("Dodaj hasło", systemImage: "plus.circle.fill") }
        }
        if let config = configs.first {
            VaultItemsSection(vaultID: config.id, key: key, browserURL: $browserURL)
            Section("Zabezpieczenia") {
                Button("Ustaw lub zmień PIN") { beginPinSetup() }
                if faceAvailable {
                    Button(faceEnrolled ? "Wyłącz Face ID" : "Włącz Face ID") {
                        do {
                            if faceEnrolled { try PasswordVaultBiometrics.remove(vaultID: config.id); faceWanted = false }
                            else {
                                try PasswordVaultCrypto.verify(envelope(config), key: key)
                                try PasswordVaultBiometrics.save(key, vaultID: config.id); faceWanted = true
                            }
                            refreshAccess()
                        } catch { self.error = "Nie udało się zmienić ustawienia Face ID." }
                    }.accessibilityIdentifier("vault-face-toggle")
                }
                Text("Sejf blokuje się po 30 sekundach bezczynności, wygaszeniu ekranu lub przejściu w tło. Podczas nagrywania lub udostępniania ekranu zawartość jest ukryta. iOS pozwala wykonać pojedynczy zrzut ekranu.")
                    .font(BrandFont.footnote)
            }
        }
        Section("Hasła") {
            TextField("Szukaj witryny lub loginu", text: $search).textInputAutocapitalization(.never)
            if records.isEmpty { Text("Brak zapisanych haseł.").foregroundStyle(.secondary) }
            ForEach(records) { record in
                if let cipher = record.evFields["vaultCipher"]?.stringValue,
                   let entry = try? PasswordVaultCrypto.decryptEntry(VaultEntry.self, value: cipher, key: key) {
                    if search.isEmpty || (entry.title + " " + entry.login + " " + entry.url + " " + entry.category).localizedCaseInsensitiveContains(search) {
                        Button { touch(); viewing = EditableVaultEntry(record: record, entry: entry) } label: {
                            VStack(alignment: .leading, spacing: 4) { Text(entry.title); Text(entry.login + " · " + entry.category).font(BrandFont.caption).foregroundStyle(.secondary) }
                        }
                    }
                } else { Text("Nie można odczytać wpisu — sprawdź kopię sejfu.").foregroundStyle(.red) }
            }
        }
    }
    @ViewBuilder private var lockedPanel: some View {
        if let config = configs.first {
            Section("Odblokuj sejf") {
                if faceEnrolled && faceAvailable {
                    Button { Task { await unlockBiometrics(config) } } label: { Label("Odblokuj Face ID", systemImage: "faceid") }
                        .buttonStyle(.borderedProminent).disabled(busy).accessibilityIdentifier("vault-face-unlock")
                }
                if let pinStatus {
                    VStack(alignment: .leading, spacing: 12) {
                        if pinStatus.legacy { Text("Wpisz dotychczasowy PIN, aby ustawić nowy kod czterocyfrowy.").font(BrandFont.footnote) }
                        SecureField("PIN do sejfu", text: $pin).keyboardType(.numberPad)
                            .privacySensitive()
                        Button("Odblokuj PIN-em") { Task { await unlockPin(config) } }
                            .disabled(busy || !canSubmitPin)
                            .buttonStyle(.bordered)
                        Text(pinStatus.remaining < PasswordVaultDevicePin.limit
                             ? "Pozostało prób: \(pinStatus.remaining). Po 5 błędnych próbach PIN zostanie wyłączony."
                             : "Po 5 błędnych próbach PIN zostanie wyłączony i sejf otworzysz hasłem głównym.")
                            .font(BrandFont.caption).foregroundStyle(pinStatus.remaining < PasswordVaultDevicePin.limit ? .red : .secondary)
                            .accessibilityIdentifier("vault-pin-remaining")
                    }
                } else {
                    Text("Na tym iPhonie nie ma aktywnego PIN-u. Odblokuj sejf hasłem głównym poniżej — potem ustawisz PIN i Face ID.")
                }
            }
        }
        if configs.isEmpty || pinStatus == nil { Section {
            DisclosureGroup(configs.isEmpty ? "Konfiguracja nowego sejfu" : "Hasło główne", isExpanded: $showAccessOptions) {
                Text("Hasło główne zabezpiecza sejf. Zapisz kod odzyskiwania poza aplikacją.")
                    .font(BrandFont.footnote)
                if recovering { TextField("Kod odzyskiwania", text: $recovery).textInputAutocapitalization(.never).autocorrectionDisabled() }
                SecureField(recovering ? "Nowe hasło główne" : "Hasło główne", text: $password)
                if configs.isEmpty || recovering { SecureField("Powtórz hasło główne", text: $confirmation) }
                Button(busy ? "Proszę czekać…" : configs.isEmpty ? "Utwórz sejf" : recovering ? "Ustaw nowe hasło" : "Odblokuj hasłem głównym") { Task { await unlockOrCreate() } }
                    .disabled(busy)
                    .accessibilityIdentifier(AppRelease.isUITesting ? "vault-state-\(debugState)-\(isActive ? "active" : "inactive")-\(phase == .active ? "foreground" : "other")" : "vault-action")
                if !configs.isEmpty {
                    Button(recovering ? "Wróć do hasła głównego" : "Użyj kodu odzyskiwania") {
                        recovering.toggle(); error = nil; password = ""; confirmation = ""; recovery = ""
                    }
                }
                if !configs.isEmpty {
                    Text("Nie pamiętasz hasła ani kodu odzyskiwania?").font(BrandFont.caption).foregroundStyle(.secondary)
                    Button("Usuń sejf i utwórz nowy", role: .destructive) { confirmReset = true }
                }
            }
        } }
    }
    private var canSubmitPin: Bool {
        pinStatus?.legacy == true ? ((6...10).contains(pin.utf8.count) && pin.utf8.allSatisfy { (48...57).contains($0) }) : PasswordVaultDevicePin.valid(pin)
    }
    private func refreshAccess() {
        faceAvailable = PasswordVaultBiometrics.available
        guard configs.count == 1, let config = configs.first,
              let value = config.evFields["vaultConfig"]?.stringValue else {
            pinStatus = nil; faceEnrolled = false; return
        }
        pinStatus = PasswordVaultDevicePin.status(id: config.id, config: value)
        faceEnrolled = PasswordVaultBiometrics.enrolled(vaultID: config.id)
        if key == nil && pinStatus == nil && !faceEnrolled { showAccessOptions = true }
    }
    /// iOS deletes the Face ID key when faces change in Settings; restore it after any successful unlock.
    private func restoreFaceID(_ key: SymmetricKey, record: Record) {
        guard faceWanted, faceAvailable, !PasswordVaultBiometrics.enrolled(vaultID: record.id) else { return }
        do {
            try PasswordVaultCrypto.verify(envelope(record), key: key)
            try PasswordVaultBiometrics.save(key, vaultID: record.id)
        } catch { self.error = "Nie udało się włączyć Face ID. Spróbuj w zabezpieczeniach sejfu." }
        refreshAccess()
    }
    private func beginPinSetup() {
        guard key != nil, isActive, screenGuard.canReveal else { return }
        newPin = ""; confirmPin = ""; error = nil
        useFaceWithNewPin = faceEnrolled || (faceAvailable && faceWanted)
        settingPin = true
    }
    private func attemptAutomaticFaceID() {
        guard !attemptedFaceID, isActive, phase == .active, key == nil, !busy,
              !showAccessOptions, screenGuard.canReveal, configs.count == 1, faceEnrolled,
              faceAvailable, let config = configs.first else {
            if !attemptedFaceID, key == nil, faceEnrolled, !screenGuard.canReveal, isActive {
                Task { try? await Task.sleep(for: .milliseconds(400)); if !attemptedFaceID && key == nil && isActive { attemptAutomaticFaceID() } }
            }
            return
        }
        attemptedFaceID = true
        Task { await unlockBiometrics(config) }
    }
    private func touch() { screenGuard.interacted() }
    private func lock() {
        NotificationCenter.default.post(name: .evVaultDidLock, object: nil)
        attemptedFaceID = true; faceContext?.invalidate(); faceContext = nil
        if AppRelease.isUITesting { debugState = "locked" }
        generation += 1; key = nil; unlockedConfig = nil
        password = ""; confirmation = ""; recovery = ""; pin = ""; newPin = ""; confirmPin = ""
        settingPin = false; pendingCreation = nil; editing = nil; viewing = nil; search = ""
        showAccessOptions = false; recovering = false; error = nil; pendingWebsite = nil; browserURL = nil
        // Explicitly copied values expire after 30s, allowing paste after switching apps.
        screenGuard.setSensitive(false)
    }
    private func unlockOrCreate() async {
        guard !busy, isActive, screenGuard.canReveal else { return }; busy = true; error = nil; defer { busy = false }
        if AppRelease.isUITesting { debugState = "started" }
        let token = generation, pass = password, confirm = confirmation, code = recovery, originalConfig = configFingerprint
        do {
            if configs.isEmpty {
                guard pass == confirm else { throw PasswordVaultCrypto.VaultError.invalid }
                if store.cloud.connected {
                    let started = Date(); await store.cloud.synchronize()
                    guard let last = store.cloud.lastSync, last >= started, configs.isEmpty else { throw PasswordVaultCrypto.VaultError.invalid }
                }
                let result = try await Task.detached(priority: .userInitiated) { try PasswordVaultCrypto.create(pass) }.value
                if AppRelease.isUITesting { debugState = "derived-\(generation == token)" }
                guard generation == token, isActive, screenGuard.canReveal, configFingerprint == originalConfig else { return }
                pendingCreation = PendingVault(envelope: result.0, key: result.1, recovery: result.2)
                if AppRelease.isUITesting { debugState = "presenting" }
            } else if let record = configs.first {
                let e = try envelope(record)
                if recovering {
                    guard pass == confirm else { throw PasswordVaultCrypto.VaultError.invalid }
                    let result = try await Task.detached(priority: .userInitiated) { let key = try PasswordVaultCrypto.recover(e, code: code); return (key, try PasswordVaultCrypto.changePassword(e, key: key, password: pass)) }.value
                    guard generation == token, isActive, screenGuard.canReveal, configFingerprint == originalConfig else { return }
                    var updated = record; updated.evFields["vaultConfig"] = .string(try encode(result.1))
                    try PasswordVaultBiometrics.remove(vaultID: record.id)
                    guard store.saveEdited(updated, original: record) else { throw PasswordVaultCrypto.VaultError.invalid }
                    unlockedConfig = configFingerprint; key = result.0; recovering = false
                } else {
                    let result = try await Task.detached(priority: .userInitiated) { try PasswordVaultCrypto.unlock(e, password: pass) }.value
                    guard generation == token, isActive, screenGuard.canReveal, configFingerprint == originalConfig else { return }
                    try PasswordVaultCrypto.verify(e, key: result); unlockedConfig = configFingerprint; key = result
                }
                password = ""; confirmation = ""; recovery = ""; showAccessOptions = false; touch()
                refreshAccess(); if let key { restoreFaceID(key, record: record) }
                if pinStatus == nil || pinStatus?.legacy == true { beginPinSetup() }
            }
        } catch { if generation == token { self.error = "Nie udało się odblokować sejfu. Sprawdź hasło, kod odzyskiwania i synchronizację." } }
    }
    private func finishCreation(_ pending: PendingVault) {
        do {
            guard pendingCreation?.id == pending.id, configs.isEmpty, isActive, screenGuard.canReveal else { throw PasswordVaultCrypto.VaultError.invalid }
            var entry = Record(); entry.workspace = .home; entry.kind = .note; entry.title = "Sejf haseł"
            entry.evFields = ["schemaVersion": .integer(2), "type": .string("note"), "entity": .string("passwordVaultConfig"), "vaultConfig": .string(try encode(pending.envelope))]
            guard store.save(entry) else { throw PasswordVaultCrypto.VaultError.invalid }
            unlockedConfig = configFingerprint; key = pending.key; touch(); password = ""; confirmation = ""; pendingCreation = nil
            refreshAccess()
            Task { try? await Task.sleep(for: .milliseconds(500)); if key != nil && pinStatus == nil { beginPinSetup() } }
        } catch { self.error = "Nie udało się zapisać sejfu." }
    }
    private func unlockBiometrics(_ record: Record) async {
        guard !busy, isActive, phase == .active, key == nil, screenGuard.canReveal,
              configs.count == 1, configs.first?.id == record.id, faceAvailable else { return }
        let token = generation, fingerprint = configFingerprint, context = LAContext()
        busy = true; authenticating = true; faceContext = context; attemptedFaceID = true
        defer { context.invalidate(); if faceContext === context { faceContext = nil }; authenticating = false; busy = false }
        do {
            let result = try await Task.detached { try PasswordVaultBiometrics.load(vaultID: record.id, context: context) }.value
            // Keychain may finish just before the system biometric sheet returns focus.
            for _ in 0..<30 where token == generation && !screenGuard.canReveal && !screenGuard.captured { try await Task.sleep(for: .milliseconds(50)) }
            guard token == generation, isActive, screenGuard.canReveal, fingerprint == configFingerprint else { return }
            try PasswordVaultCrypto.verify(envelope(record), key: result)
            unlockedConfig = configFingerprint; key = result; pin = ""; touch()
            if pinStatus == nil || pinStatus?.legacy == true { beginPinSetup() }
        } catch {
            guard token == generation else { return }
            let code = (error as NSError).code
            if code == Int(errSecItemNotFound) {
                refreshAccess()
                self.error = "iOS wyłączył Face ID dla sejfu (zmiana twarzy w Ustawieniach). Otwórz sejf PIN-em — Face ID włączy się ponownie."
            } else if code == Int(errSecUserCanceled) || code == -128 {
                self.error = nil
            } else {
                self.error = pinStatus == nil ? "Face ID nie rozpoznało twarzy. Użyj hasła głównego." : "Face ID nie rozpoznało twarzy. Wpisz PIN."
            }
        }
    }
    private func configurePin() async {
        guard !busy, let key, let record = configs.first,
              let config = record.evFields["vaultConfig"]?.stringValue else { return }
        let value = newPin, token = generation
        guard value == confirmPin, PasswordVaultDevicePin.valid(value) else {
            error = "Oba PIN-y muszą mieć te same cztery cyfry."; return
        }
        busy = true; defer { busy = false }
        do {
            try PasswordVaultCrypto.verify(envelope(record), key: key)
            let item = try await Task.detached { try PasswordVaultDevicePin.prepare(pin: value, key: key, id: record.id, config: config) }.value
            guard generation == token, isActive, screenGuard.canReveal, self.key != nil,
                  configs.count == 1, configs.first?.id == record.id,
                  configs.first?.evFields["vaultConfig"]?.stringValue == config else { return }
            try PasswordVaultDevicePin.save(item, id: record.id)
            newPin = ""; confirmPin = ""; settingPin = false; error = nil; touch()
            if faceAvailable && !faceEnrolled { faceWanted = useFaceWithNewPin }
            if useFaceWithNewPin && !faceEnrolled {
                do { try PasswordVaultBiometrics.save(key, vaultID: record.id) }
                catch { self.error = "PIN zapisany. Face ID można włączyć w zabezpieczeniach sejfu." }
            }
            refreshAccess()
        } catch {
            guard generation == token else { return }
            let failure = error as NSError
            if failure.domain == NSOSStatusErrorDomain {
                self.error = "iOS nie pozwolił zapisać PIN-u w pęku kluczy (kod \(failure.code))."
            } else {
                self.error = "Nie udało się ustawić PIN-u."
            }
        }
    }
    private func unlockPin(_ record: Record) async {
        guard !busy, isActive, screenGuard.canReveal, canSubmitPin, let config = record.evFields["vaultConfig"]?.stringValue else { return }
        let value = pin, token = generation
        pin = ""
        busy = true; error = nil; defer { busy = false }
        do {
            let result = try await Task.detached { try PasswordVaultDevicePin.unlock(pin: value, id: record.id, config: config) }.value
            guard generation == token, isActive, screenGuard.canReveal, configs.count == 1,
                  configs.first?.id == record.id,
                  configs.first?.evFields["vaultConfig"]?.stringValue == config else { return }
            try PasswordVaultCrypto.verify(envelope(record), key: result)
            unlockedConfig = configFingerprint; key = result; pin = ""; touch()
            refreshAccess(); restoreFaceID(result, record: record)
            if pinStatus?.legacy == true { beginPinSetup() }
        } catch {
            guard generation == token else { return }
            refreshAccess()
            switch error as? PasswordVaultDevicePin.PinError {
            case .disabled?: self.error = "PIN wyłączony po 5 błędnych próbach. Odblokuj sejf hasłem głównym i ustaw nowy PIN."
            case .incorrect(let left)?: self.error = left > 0 ? "Nieprawidłowy PIN. Pozostało prób: \(left)." : "Nieprawidłowy PIN."
            default: self.error = "PIN jest niedostępny na tym iPhonie. Odblokuj sejf hasłem głównym."
            }
        }
    }
    private func saveEntry(_ item: VaultEntry, original: Record?) {
        guard let key, isActive, screenGuard.canReveal else { return }
        do {
            let ciphertext = try PasswordVaultCrypto.encryptEntry(item, key: key)
            var entry = original ?? Record(); entry.workspace = .home; entry.kind = .note; entry.title = "Wpis sejfu"
            var fields = entry.evFields; fields["schemaVersion"] = .integer(2); fields["type"] = .string("note"); fields["entity"] = .string("passwordVaultEntry"); fields["vaultCipher"] = .string(ciphertext); entry.evFields = fields
            let saved = original.map { store.saveEdited(entry, original: $0) } ?? store.save(entry)
            if saved { editing = nil; touch() } else { throw PasswordVaultCrypto.VaultError.invalid }
        } catch { self.error = "Nie udało się zapisać wpisu." }
    }
}
private struct PendingVault: Identifiable { let id = UUID(); let envelope: PasswordVaultCrypto.Envelope; let key: SymmetricKey; let recovery: String }
private struct EditableVaultEntry: Identifiable { let id = UUID(); let record: Record?; let entry: VaultEntry }

private struct VaultEntryEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var item: VaultEntry
    @State private var show = false
    @State private var passwordLength = 20
    let save: (VaultEntry) -> Void
    init(initial: VaultEntry, save: @escaping (VaultEntry) -> Void) { _item = State(initialValue: initial); self.save = save }
    var body: some View {
        NavigationStack { Form {
            TextField("Nazwa", text: $item.title)
            TextField("Adres strony", text: $item.url).textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
            TextField("Login / e-mail", text: $item.login).textInputAutocapitalization(.never).autocorrectionDisabled()
            HStack { if show { TextField("Hasło", text: $item.password).textInputAutocapitalization(.never).autocorrectionDisabled() } else { SecureField("Hasło", text: $item.password) }; Button(show ? "Ukryj" : "Pokaż") { show.toggle() } }
            Stepper("Długość hasła: \(passwordLength)", value: $passwordLength, in: 12...40)
            Button("Wygeneruj silne hasło") { if let value = try? PasswordVaultCrypto.generate(length: passwordLength) { item.password = value; show = true } }
            Picker("Kategoria", selection: $item.category) { ForEach(["Inne", "Poczta", "Banki", "Zakupy", "Dom"], id: \.self) { Text($0) } }
            TextField("Notatka", text: $item.notes, axis: .vertical).lineLimit(2...6)
        }.navigationTitle("Hasło").navigationBarTitleDisplayMode(.inline).toolbar {
            ToolbarItemGroup(placement: .keyboard) { Spacer(); Button("Gotowe") { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) } }
            ToolbarItem(placement: .cancellationAction) { Button("Anuluj") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) { Button("Zapisz") { save(item) }.disabled(item.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || item.password.isEmpty) }
        } }
    }
}
private struct VaultEntryDetails: View {
    @Environment(\.dismiss) private var dismiss
    let entry: VaultEntry; let openWebsite: (URL) -> Void; let edit: () -> Void; let delete: () -> Void
    @Environment(\.openURL) private var openURL
    @State private var visible = false
    @State private var confirming = false
    private func copy(_ value: String) { VaultPasteboard.copy(value) }
    private var website: URL? {
        let text = entry.url.trimmingCharacters(in: .whitespacesAndNewlines)
        let first = URL(string: text)
        let url = first?.scheme == nil ? URL(string: "https://" + text) : first
        guard let url, ["http", "https"].contains(url.scheme?.lowercased() ?? ""), url.host != nil else { return nil }
        return url
    }
    var body: some View {
        NavigationStack { List {
            if !entry.url.isEmpty { LabeledContent("Strona", value: entry.url); if let url = website { Button("Otwórz w przeglądarce sejfu") { openWebsite(url) }; Button("Otwórz w domyślnej przeglądarce") { openURL(url) } } }
            if !entry.login.isEmpty { HStack { LabeledContent("Login", value: entry.login); Button { copy(entry.login) } label: { Image(systemName: "doc.on.doc") } } }
            HStack { LabeledContent("Hasło", value: visible ? entry.password : "••••••••••••"); Button { visible.toggle() } label: { Image(systemName: visible ? "eye.slash" : "eye") }; Button { copy(entry.password) } label: { Image(systemName: "doc.on.doc") } }
            if !entry.notes.isEmpty { LabeledContent("Notatka", value: entry.notes) }
            Text("Skopiuj login lub hasło, przełącz się do strony lub aplikacji i wklej. Schowek wygasa po 30 sekundach. To nie jest systemowe autouzupełnianie.").font(BrandFont.footnote).foregroundStyle(.secondary)
            LabeledContent("Kategoria", value: entry.category)
            Button("Edytuj", action: edit)
            Button("Usuń", role: .destructive) { confirming = true }
        }.navigationTitle(entry.title).navigationBarTitleDisplayMode(.inline).toolbar { ToolbarItem(placement: .cancellationAction) { Button("Zamknij") { dismiss() } } }
            .confirmationDialog("Usunąć wpis?", isPresented: $confirming) { Button("Usuń", role: .destructive, action: delete) }
        }
    }
}
