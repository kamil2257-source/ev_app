import Foundation
import Combine
import UIKit
import UserNotifications
import WidgetKit

@MainActor
final class Store: ObservableObject {
    @Published private(set) var records: [Record] = []
    @Published private(set) var taskNumbers: [UUID: Int] = [:]
    @Published var error: String?
    @Published private(set) var widgetStatus = "Sprawdzanie połączenia…"
    let directory: URL
    private var storageHealthy = true
    private var notificationRevision = 0
    lazy var cloud = CloudSync(store: self)
    var canSynchronize: Bool { storageHealthy }
    var dataURL: URL { directory.appendingPathComponent("records.json") }
    init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let testID = AppRelease.uiTestSessionID
        directory = AppRelease.isUITesting
            ? support.appendingPathComponent("ELEKTROVOLT-UITests/" + testID.uuidString, isDirectory: true)
            : support.appendingPathComponent("ELEKTROVOLT", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: dataURL.path) {
                records = try JSONDecoder().decode([Record].self, from: Data(contentsOf: dataURL))
                taskNumbers = TaskOrder.numbers(records)
            }
        } catch {
            storageHealthy = false
            self.error = "Nie udało się odczytać danych. Zapis jest zablokowany, aby ich nie nadpisać. Przywróć poprawną kopię zapasową. Szczegóły: \(error.localizedDescription)"
        }
    }
    func list(_ workspace: Workspace, _ kind: RecordKind? = nil) -> [Record] {
        records.filter { $0.workHours == nil && !$0.isHomeModuleRecord && $0.workspace == workspace && (kind == nil || $0.kind == kind) }.sorted { $0.created > $1.created }
    }
    func taskNumber(_ id: UUID) -> Int? { taskNumbers[id] }
    func name(_ id: UUID?) -> String { records.first { $0.id == id }?.title ?? "Bez obiektu" }
    func record(_ id: UUID) -> Record? { records.first { $0.id == id } }
    @discardableResult
    private func commit(_ next: [Record], scheduleSync: Bool = true) -> Bool {
        guard storageHealthy else { error = "Najpierw przywróć poprawną kopię zapasową."; return false }
        do {
            let data = try JSONEncoder().encode(next)
            try data.write(to: dataURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            records = next
            taskNumbers = TaskOrder.numbers(next)
            scheduleNotifications()
            publishWidget()
            if scheduleSync && !AppRelease.isUITesting { cloud.localChanged() }
            return true
        } catch { self.error = "Nie zapisano zmian: \(error.localizedDescription)"; return false }
    }
    @discardableResult
    func applySynchronizedRecords(_ next: [Record]) -> Bool { commit(next, scheduleSync: false) }
    @discardableResult
    func saveEdited(_ entry: Record, original: Record) -> Bool {
        guard let current = record(entry.id) else {
            if original.title.isEmpty { return save(entry) }
            let copy = entry.conflictCopy()
            return save(copy)
        }
        do {
            let merged = try RecordMerger.merge(base: original, local: entry, remote: current)
            if merged.conflict { let copy = entry.conflictCopy(); return save(copy) }
            if let record = merged.record { return save(record) }
            return false
        } catch { self.error = error.localizedDescription; return false }
    }
    @discardableResult
    func save(_ entry: Record) -> Bool {
        var entry = entry
        entry.title = entry.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if let hours = entry.workHours, (!hours.valid || entry.workspace != .work || entry.kind != .note) { error = "Sprawdź datę i godziny pracy."; return false }
        guard !entry.title.isEmpty else { error = "Podaj tytuł."; return false }
        if let prev = records.first(where: { $0.id == entry.id }) {
            if prev.title.lowercased() != entry.title.lowercased() { entry.title = Record.uniqueTitle(entry, among: records) }
        } else { entry.title = Record.uniqueTitle(entry, among: records) }
        guard entry.costs.allSatisfy({ $0.price.isFinite && $0.quantity.isFinite && $0.price >= 0 && $0.quantity >= 0 }), entry.vat.isFinite, entry.vat >= 0, entry.vat <= 100 else { error = "Sprawdź wartości kosztorysu."; return false }
        var next = records
        // Wykonane zadanie/usterka otwarte ponownie: wpis „Wykonana praca” znika z historii (tak samo jak w Windows).
        if entry.isAction, !entry.done, let prev = records.first(where: { $0.id == entry.id }), prev.done, let hid = prev.historyID {
            next.removeAll { $0.id == hid && $0.kind == .work }; entry.historyID = nil
        }
        if let index = next.firstIndex(where: { $0.id == entry.id }) { next[index] = entry } else { next.append(entry) }
        if entry.kind == .device || entry.kind == .folder {
            for i in next.indices where (entry.kind == .device ? next[i].deviceID == entry.id : next[i].folderID == entry.id) {
                next[i].siteID = entry.siteID; next[i].workspace = entry.workspace
            }
        }
        return commit(next)
    }
    func importFinance(_ data: Data) -> Int? {
        do {
            let incoming = try FinanceImport.records(data)
            let added = try FinanceImport.additions(incoming, to: records)
            if added.isEmpty { return 0 }
            return commit(records + added) ? added.count : nil
        } catch { self.error = error.localizedDescription; return nil }
    }
    /// Usuwa cały sejf (konfigurację, wpisy i pliki). Usunięcie synchronizuje się na Windows.
    @discardableResult func resetVault() -> Int {
        let removed = records.filter { $0.workspace == .home && $0.isVaultRecord }.count
        if commit(records.filter { !($0.workspace == .home && $0.isVaultRecord) }) { cleanUnusedPhotos(); return removed }
        return 0
    }
    func delete(_ entry: Record) {
        guard !records.contains(where: { $0.siteID == entry.id || $0.folderID == entry.id || $0.deviceID == entry.id }) else { error = "Folder lub obiekt zawiera wpisy. Najpierw przenieś lub usuń ich zawartość."; return }
        if commit(records.filter({ $0.id != entry.id })) { cleanUnusedPhotos() }
    }
    /// Przywraca wykonane zadanie/usterkę jako „Do zrobienia” (open) albo „W toku” (progress).
    @discardableResult
    func reopen(_ id: UUID, status: String) -> Bool {
        guard var r = record(id), r.isAction, r.done, ["open", "progress", "blocked"].contains(status) else { return false }
        r.taskStatus = status; return save(r)
    }
    func toggle(_ entry: Record) {
        guard entry.isAction else { return }
        if entry.done { var reopened = entry; reopened.done = false; _ = save(reopened); return }
        guard entry.kind != .inspection || entry.checkpoints.allSatisfy(\.done) else { error = "Wykonaj wszystkie punkty checklisty przed zakończeniem przeglądu."; return }
        var next = records
        var finished = entry
        finished.done = true
        var folder = records.first { $0.kind == .folder && ($0.id == entry.folderID || (entry.folderID == nil && entry.siteID != nil && $0.siteID == entry.siteID && $0.workspace == entry.workspace)) }
        if folder == nil {
            var created = Record(); created.kind = .folder; created.workspace = entry.workspace
            created.title = entry.siteID == nil ? entry.title : name(entry.siteID)
            created.siteID = entry.siteID; created.industry = entry.industry
            folder = created; next.append(created)
        }
        finished.folderID = folder?.id
        let historyID = entry.historyID ?? UUID()
        finished.historyID = historyID
        next.removeAll { $0.id == entry.id || $0.id == historyID }
        next.append(finished)
        var history = finished; history.id = historyID; history.kind = .work
        history.hasDate = true; history.date = Date(); history.reminderEnabled = false
        next.append(history)
        if entry.kind == .inspection && entry.repeatMonths > 0 && entry.hasDate && entry.nextID == nil,
           let date = Calendar.current.date(byAdding: .month, value: entry.repeatMonths, to: entry.date) {
            var following = entry; following.id = UUID(); following.historyID = nil; following.nextID = nil
            following.folderID = folder?.id; following.done = false; following.date = date
            following.photoIDs = []; following.created = Date()
            following.checkpoints = entry.checkpoints.map { var item = $0; item.id = UUID(); item.done = false; return item }
            if entry.reminderEnabled {
                following.reminderDate = date.addingTimeInterval(entry.reminderDate.timeIntervalSince(entry.date))
            }
            if let index = next.firstIndex(where: { $0.id == entry.id }) { next[index].nextID = following.id }
            next.append(following)
        }
        let nextInspectionID = next.first(where: { $0.id == entry.id })?.nextID
        if entry.kind == .inspection, let deviceID = entry.deviceID,
           let following = next.first(where: { $0.id == nextInspectionID }),
           let deviceIndex = next.firstIndex(where: { $0.id == deviceID }) {
            next[deviceIndex].hasDate = true; next[deviceIndex].date = following.date
        }
        _ = commit(next)
    }
    func toggleCheckpoint(recordID: UUID, checkpointID: UUID) {
        guard var entry = record(recordID), (entry.kind == .task || entry.kind == .inspection),
              let i = entry.checkpoints.firstIndex(where: { $0.id == checkpointID }) else { return }
        entry.checkpoints[i].done.toggle(); _ = save(entry)
    }
    func photoURL(_ name: String) -> URL { directory.appendingPathComponent(name) }
    func addAttachment(_ url: URL) throws -> EVAttachment {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let name = UUID().uuidString + ".evfile"
        let target = photoURL(name)
        try FileManager.default.copyItem(at: url, to: target)
        try FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: target.path)
        return EVAttachment(storageName: name, name: url.lastPathComponent)
    }
    func exportAttachment(_ attachment: EVAttachment) throws -> URL {
        guard EVAttachment.isSafe(attachment.storageName) else { throw CocoaError(.fileReadInvalidFileName) }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = (attachment.name as NSString).lastPathComponent
        guard !name.isEmpty, name != ".", name != ".." else { throw CocoaError(.fileReadInvalidFileName) }
        let target = folder.appendingPathComponent(name)
        try FileManager.default.copyItem(at: photoURL(attachment.storageName), to: target)
        return target
    }
    func addPhoto(_ data: Data) throws -> String {
        guard let image = UIImage(data: data) else { throw CocoaError(.fileReadCorruptFile) }
        let scale = min(1, 1800 / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        let reduced = UIGraphicsImageRenderer(size: size, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        guard let jpg = reduced.jpegData(compressionQuality: 0.85) else { throw CocoaError(.fileWriteUnknown) }
        let name = UUID().uuidString + ".jpg"
        try jpg.write(to: photoURL(name), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        return name
    }
    private func cleanUnusedPhotos() {
        let used = Set(records.flatMap(\.managedFiles))
        guard let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else { return }
        for file in files where ["jpg", "evfile"].contains(file.pathExtension) && !used.contains(file.lastPathComponent) { try? FileManager.default.removeItem(at: file) }
    }
    func requestNotifications() async {
        do {
            let granted = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound])
            if !granted { error = "Powiadomienia są wyłączone. Włącz je w Ustawieniach iPhone’a → Powiadomienia → EV app." }
            scheduleNotifications()
        } catch { self.error = "Nie udało się włączyć powiadomień: \(error.localizedDescription)" }
    }
    /// Użytkownik zobaczył aplikację — powiadomienia uznajemy za wyświetlone.
    func clearBadge() {
        guard !AppRelease.isUITesting else { return }
        UNUserNotificationCenter.current().setBadgeCount(0) { _ in }
    }
    func scheduleNotifications() {
        guard !AppRelease.isUITesting else { return }
        notificationRevision += 1
        let revision = notificationRevision
        let center = UNUserNotificationCenter.current()
        let active = records.filter { ($0.alarmDate ?? .distantPast) > Date() }.sorted { $0.reminderDate < $1.reminderDate }
        Task {
            let settings = await center.notificationSettings()
            guard revision == notificationRevision else { return }
            center.removeAllPendingNotificationRequests()
            guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return }
            // iOS keeps a limited queue. Reconcile the nearest 60 alarms on every app activation and save.
            // Plakietka na ikonie jak w komunikatorach: każde kolejne przypomnienie zwiększa licznik
            // niewyświetlonych; otwarcie aplikacji zeruje licznik (clearBadge) i numeruje przyszłe od nowa.
            for (index, entry) in active.prefix(60).enumerated() {
                guard revision == notificationRevision else { return }
                let content = UNMutableNotificationContent()
                content.badge = NSNumber(value: index + 1)
                content.title = entry.title
                if FinancePlan.isPayment(entry) {
                    content.body = "Płatność " + HomeFinance.money(FinancePlan.int(entry.evFields["amountCents"])) + " · termin " + (entry.evFields["dueDay"]?.stringValue ?? "")
                } else {
                    content.body = "\(entry.workspace.rawValue) · \(entry.kind.rawValue)\(entry.important.isEmpty ? "" : " · " + String(entry.important.prefix(160)))"
                }
                content.sound = .default
                content.userInfo = ["recordID": entry.id.uuidString]
                let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: entry.reminderDate)
                let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
                do { try await center.add(UNNotificationRequest(identifier: entry.id.uuidString, content: content, trigger: trigger)) }
                catch { self.error = "Nie dodano przypomnienia dla „\(entry.title)”: \(error.localizedDescription)" }
            }
        }
    }
    func configureWeeklyBackup(_ folder: URL) throws {
        let access = folder.startAccessingSecurityScopedResource()
        defer { if access { folder.stopAccessingSecurityScopedResource() } }
        let bookmark = try folder.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)
        UserDefaults.standard.set(bookmark, forKey: "ev-weekly-folder")
        UserDefaults.standard.removeObject(forKey: "ev-weekly-last")
        runWeeklyBackup()
    }
    /// Kopia na Dysk Google (folder ev_app_backup wybrany w Plikach): codziennie, co tydzień albo tylko ręcznie.
    static var backupFrequency: String {
        get { UserDefaults.standard.string(forKey: "ev-weekly-frequency") ?? "weekly" }
        set { UserDefaults.standard.set(newValue, forKey: "ev-weekly-frequency") }
    }
    func backupNow() throws {
        guard UserDefaults.standard.data(forKey: "ev-weekly-folder") != nil else { throw BackupFolderMissing() }
        runWeeklyBackup(force: true)
        if let error = UserDefaults.standard.string(forKey: "ev-weekly-error") { throw BackupFailed(errorDescription: error) }
    }
    struct BackupFolderMissing: LocalizedError { var errorDescription: String? { "Najpierw wybierz folder ev_app_backup na Dysku Google." } }
    struct BackupFailed: LocalizedError { let errorDescription: String? }
    func runWeeklyBackup(force: Bool = false) {
        let prefs = UserDefaults.standard
        guard let bookmark = prefs.data(forKey: "ev-weekly-folder") else { return }
        let now = Date()
        let interval: TimeInterval = Store.backupFrequency == "daily" ? 86400 : 7 * 86400
        if !force && Store.backupFrequency == "off" { return }
        if !force, let last = prefs.object(forKey: "ev-weekly-last") as? Date, now.timeIntervalSince(last) < interval { return }
        do {
            var stale = false
            let folder = try URL(resolvingBookmarkData: bookmark, options: [], relativeTo: nil, bookmarkDataIsStale: &stale)
            let access = folder.startAccessingSecurityScopedResource()
            defer { if access { folder.stopAccessingSecurityScopedResource() } }
            if stale { prefs.set(try folder.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil), forKey: "ev-weekly-folder") }
            let device = prefs.string(forKey: "ev-backup-device") ?? UUID().uuidString
            prefs.set(device, forKey: "ev-backup-device")
            let prefix = "EV-app-iPhone-" + device.prefix(8) + "-"
            let source = try makeBackup()
            defer { try? FileManager.default.removeItem(at: source) }
            let stamp = ISO8601DateFormatter().string(from: now).replacingOccurrences(of: ":", with: "-").replacingOccurrences(of: "T", with: "_").prefix(19)
            let filename = prefix + stamp + ".evbackup"
            var coordinationError: NSError?
            var writeError: Error?
            NSFileCoordinator().coordinate(writingItemAt: folder, options: .forMerging, error: &coordinationError) { target in
                do { try FileManager.default.copyItem(at: source, to: target.appendingPathComponent(filename)) }
                catch { writeError = error }
            }
            if let coordinationError { throw coordinationError }
            if let writeError { throw writeError }
            prefs.set(now, forKey: "ev-weekly-last")
            prefs.removeObject(forKey: "ev-weekly-error")
            let owned = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).filter { $0.lastPathComponent.hasPrefix(prefix) && $0.pathExtension == "evbackup" }.sorted { $0.lastPathComponent > $1.lastPathComponent }
            for old in owned.dropFirst(14) { try FileManager.default.removeItem(at: old) }
        } catch { prefs.set(error.localizedDescription, forKey: "ev-weekly-error") }
    }
    func makeBackup() throws -> URL {
        try BackupArchive.write(records: records, directory: directory)
    }
    func restore(_ url: URL) throws {
        let access = url.startAccessingSecurityScopedResource(); defer { if access { url.stopAccessingSecurityScopedResource() } }
        let imported = try BackupArchive.read(url: url, directory: directory)
        let previousHealth = storageHealthy; storageHealthy = true
        if !commit(imported.records) {
            storageHealthy = previousHealth
            for name in imported.newPhotos { try? FileManager.default.removeItem(at: photoURL(name)) }
            throw CocoaError(.fileWriteUnknown)
        }
        cleanUnusedPhotos()
    }
    func publishWidget() {
        guard !AppRelease.isUITesting else { return }
        guard storageHealthy else { return }
        do {
            if try WidgetStorage.write(records: records) {
                widgetStatus = "Połączony z danymi na iPhonie"
            } else {
                widgetStatus = "Brak połączenia z danymi widżetu"
            }
            WidgetCenter.shared.reloadTimelines(ofKind: "ELEKTROVOLT.Today")
        } catch { widgetStatus = "Nie udało się odświeżyć danych. Spróbuj ponownie lub połącz widżet kodem." }
    }
}
