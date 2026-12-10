import Foundation
func require(_ condition: Bool, _ message: String) {
    if !condition { fatalError(message) }
}
var work = Record()
require(!work.reminderEnabled && !work.hasDate && !work.done, "Nowy wpis musi być pusty, bez alarmów")
work.workspace = .home
work.kind = .estimate
work.title = "Test kosztorysu"
work.folderID = UUID()
work.important = "Zażółć gęślą jaźń"
work.photoIDs = ["test.jpg"]
work.costs = [CostLine(title: "Kabel", quantity: 10, unit: "m", price: 3), CostLine(title: "Montaż", quantity: 2, unit: "godz.", price: 100, labor: true)]
require(abs(work.net - 230) < 0.001 && abs(work.gross - 282.90) < 0.001, "Błąd kosztorysu VAT")
let data = try JSONEncoder().encode(Backup(records: [work], photos: []))
let restored = try JSONDecoder().decode(Backup.self, from: data)
require(restored.records[0].folderID == work.folderID, "Kopia musi zachować przypisanie folderu")
require(restored.records[0].important == work.important && restored.records[0].workspace == .home, "Kopia musi zachować polskie znaki i moduł")
require(restored.records[0].photoIDs == work.photoIDs, "Kopia musi zachować referencje zdjęć")
require(work.alarmDate == nil, "Wyłączony alarm nie może trafić do kolejki")
work.reminderEnabled = true
require(work.alarmDate != nil, "Aktywny alarm musi mieć datę")
work.done = true
require(work.alarmDate == nil, "Wykonane zadanie nie powinno przypominać")
print("PASS: czysty start, kalkulacja VAT, zapis/odczyt kopii, foldery, polskie znaki, wyłączanie alarmów wykonanych prac")

// Version 1.0 records did not contain deviceID. Optional additions must decode.
var legacyObject = try JSONSerialization.jsonObject(with: JSONEncoder().encode(work)) as! [String: Any]
legacyObject.removeValue(forKey: "deviceID")
let oldRecord = try JSONDecoder().decode(Record.self, from: JSONSerialization.data(withJSONObject: legacyObject))
require(oldRecord.deviceID == nil && oldRecord.photoIDs == work.photoIDs, "Aktualizacja nie może utracić danych wersji 1.0")
let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
let source = root.appendingPathComponent("source")
let target = root.appendingPathComponent("target")
try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: root) }
var manyPhotos = Record(); manyPhotos.title = "51 zdjęć"; manyPhotos.kind = .note
for n in 0..<51 {
    let name = "photo-\(n).jpg"
    manyPhotos.photoIDs.append(name)
    try Data(repeating: UInt8(n), count: n == 50 ? 2_500_000 : 111).write(to: source.appendingPathComponent(name))
}
let archive = try BackupArchive.write(records: [manyPhotos], directory: source)
defer { try? FileManager.default.removeItem(at: archive) }
let imported = try BackupArchive.read(url: archive, directory: target)
require(imported.records[0].photoIDs.count == 51 && imported.newPhotos.count == 51, "Kopia musi działać powyżej starego limitu 20 zdjęć")
for i in manyPhotos.photoIDs.indices {
    let original = try Data(contentsOf: source.appendingPathComponent(manyPhotos.photoIDs[i]))
    let result = try Data(contentsOf: target.appendingPathComponent(imported.records[0].photoIDs[i]))
    require(original == result, "Zdjęcia muszą wracać bajt w bajt")
}
let legacy = Backup(records: [work], photos: [PhotoBlob(name: "test.jpg", data: Data([1, 2, 3]))])
let legacyURL = root.appendingPathComponent("old.json")
try JSONEncoder().encode(legacy).write(to: legacyURL)
let restoredLegacy = try BackupArchive.read(url: legacyURL, directory: target)
require(restoredLegacy.records[0].important == work.important, "Stara kopia JSON musi pozostać obsługiwana")
let invalidURL = root.appendingPathComponent("truncated.evbackup")
let archiveData = try Data(contentsOf: archive)
try archiveData.dropLast(3).write(to: invalidURL)
let beforeFiles = try Set(FileManager.default.contentsOfDirectory(atPath: target.path))
do { _ = try BackupArchive.read(url: invalidURL, directory: target); fatalError("Uszkodzona kopia nie może zostać zaakceptowana") }
catch { }
let afterFiles = try Set(FileManager.default.contentsOfDirectory(atPath: target.path))
require(beforeFiles == afterFiles, "Nieudany import musi sprzątać zdjęcia i zachowywać poprzednie pliki")
var taskA = Record(); taskA.workspace = .home; taskA.title = "A"; taskA.hasDate = true; taskA.date = Date(timeIntervalSince1970: 100)
var taskB = Record(); taskB.workspace = .work; taskB.title = "B"
var completed = taskA; completed.id = UUID(); completed.done = true
var later = taskA; later.id = UUID(); later.title = "Późniejsze"; later.date = Date(timeIntervalSince1970: 200)
var reminder = taskB; reminder.id = UUID(); reminder.title = "Alarm"; reminder.reminderEnabled = true; reminder.reminderDate = Date(timeIntervalSince1970: 150)
let otherEntries: [Record] = RecordKind.allCases.filter { $0 != .task }.map { kind in
    var entry = Record(); entry.kind = kind; entry.title = kind.rawValue; return entry
}
let snapshot = WidgetSnapshot.make(records: [taskB, completed, later, reminder, taskA] + otherEntries)
require(snapshot.items.count == 4 && snapshot.items.allSatisfy { $0.kind == .task }, "Widżet może zawierać wyłącznie niewykonane zadania, bez przeglądów, usterek i pozostałych wpisów")
require(snapshot.items(in: .home).map(\.id) == [taskA.id, later.id], "Dom musi mieć własną listę zadań w kolejności terminów")
require(snapshot.items(in: .work).map(\.id) == [reminder.id, taskB.id], "Praca musi uwzględniać alarm i umieszczać zadania bez daty na końcu")
let oldSnapshot = WidgetSnapshot(updated: Date(), items: [
    WidgetItem(id: UUID(), title: "Stary przegląd", workspace: .home, date: nil, kind: .inspection),
    WidgetItem(id: UUID(), title: "Stara usterka", workspace: .work, date: nil, kind: .issue),
    WidgetItem(id: taskA.id, title: taskA.title, workspace: .home, date: taskA.date, kind: .task)
])
let decodedSnapshot = try JSONDecoder().decode(WidgetSnapshot.self, from: JSONEncoder().encode(oldSnapshot))
require(decodedSnapshot.items(in: .home).map(\.id) == [taskA.id] && decodedSnapshot.items(in: .work).isEmpty, "Stare dane widżetu nie mogą ponownie pokazać przeglądów ani usterek")
let link = WidgetRoute.url(action: "record", workspace: .home, recordID: taskA.id)
let route = WidgetRoute(url: link)
require(route?.workspace == .home && route?.recordID == taskA.id, "Widżet musi otwierać właściwy moduł i zadanie")
let workRoute = WidgetRoute(url: WidgetRoute.url(action: "record", workspace: .work, recordID: taskB.id))
require(workRoute?.workspace == .work && workRoute?.recordID == taskB.id, "Zadanie z Pracy nie może otwierać się w Domu")
require(WidgetRoute(url: URL(string: "https://example.com")!) == nil, "Obcy adres nie może otwierać zadania")
var taskWithPoints = Record(); taskWithPoints.kind = .task; taskWithPoints.title = "Zadanie z podzadaniami"; taskWithPoints.industry = "Inne"
taskWithPoints.checkpoints = [Checkpoint(title: "Krok 1", done: true), Checkpoint(title: "Krok 2", done: false)]
let savedTask = try JSONDecoder().decode(Record.self, from: JSONEncoder().encode(taskWithPoints))
require(savedTask.checkpoints.count == 2 && savedTask.checkpoints[0].done && !savedTask.checkpoints[1].done && !savedTask.done, "Zapis zadania musi zachować wykonane i niewykonane podzadania bez kończenia całego zadania")
require(savedTask.checkpoints.map(\.id) == taskWithPoints.checkpoints.map(\.id), "Aktualizacja nie może usuwać ani zmieniać identyfikatorów podzadań")
require(industries.contains("Inne") && industrySymbol("CCTV") == "video.fill", "Branże muszą zawierać Inne oraz ikonę kamery dla CCTV")
let windowsBackup = root.appendingPathComponent("windows.evbackup")
let windowsBackupData = Data(base64Encoded: "RVZCQUNLVVAyCgAAAAAAAAKieyJ2ZXJzaW9uIjoyLCJyZWNvcmRzIjpbeyJpZCI6IjY0MEFCREUxLTcxMzktNDVERC05NUVGLUY2REZFQ0MwMjU2NiIsIndvcmtzcGFjZSI6IlByYWNhIiwia2luZCI6IlphZGFuaWUiLCJ0aXRsZSI6IlphZGFuaWUgeiBXaW5kb3dzIiwibm90ZXMiOiIiLCJpbXBvcnRhbnQiOiIiLCJhZGRyZXNzIjoiIiwibW9kZWwiOiIiLCJzZXJpYWwiOiIiLCJpbmR1c3RyeSI6IklubmUiLCJzZXJ2aWNlIjpmYWxzZSwidXJnZW5jeSI6Ik5vcm1hbG5hIiwiZG9uZSI6ZmFsc2UsImhhc0RhdGUiOnRydWUsImRhdGUiOjgxNTM0NzIwMCwicmVtaW5kZXJFbmFibGVkIjpmYWxzZSwicmVtaW5kZXJEYXRlIjo4MTUzNTA4MDAsInJlcGVhdE1vbnRocyI6MCwiY2hlY2twb2ludHMiOlt7ImlkIjoiMjYwMEY1MDMtQTc0MS00NEUwLUJERjEtRjY0QjlDMjVFQjJBIiwidGl0bGUiOiJQaWVyd3N6eSBrcm9rIiwiZG9uZSI6dHJ1ZSwic2VydmljZSI6ZmFsc2V9LHsiaWQiOiI5NjE4QkQ2NC02RDAxLTRFOEUtQkU0Qi05RkRCN0VFNzg4MzMiLCJ0aXRsZSI6IkRydWdpIGtyb2siLCJkb25lIjpmYWxzZSwic2VydmljZSI6ZmFsc2V9XSwicGhvdG9JRHMiOlsid2luZG93cy5qcGciXSwiY29zdHMiOltdLCJ2YXQiOjIzLCJjcmVhdGVkIjo4MTU5MTkyMzkuMDcxMDAwMX1dLCJwaG90b3MiOlsid2luZG93cy5qcGciXX0AAAAAAAAABAECAwQ=")!
try windowsBackupData.write(to: windowsBackup)
let fromWindows = try BackupArchive.read(url: windowsBackup, directory: target)
require(fromWindows.records.count == 1 && fromWindows.records[0].industry == "Inne", "Kopia Windows musi być zgodna z aplikacją iPhone")
require(fromWindows.records[0].checkpoints.count == 2 && fromWindows.records[0].checkpoints[0].done && !fromWindows.records[0].checkpoints[1].done, "Kopia Windows musi zachować stan wszystkich podzadań")
require(fromWindows.records[0].date == Date(timeIntervalSinceReferenceDate: 815347200), "Daty Windows i iPhone muszą mieć tę samą epokę")
let windowsPhoto = try Data(contentsOf: target.appendingPathComponent(fromWindows.records[0].photoIDs[0]))
require(windowsPhoto == Data([1, 2, 3, 4]), "Zdjęcia z Windows muszą być odtworzone bez zmiany bajtów")
print("PASS: migracja danych 1.0, 51 zdjęć bez limitu, strumieniowa kopia, zgodność zdjęć, stary JSON, uszkodzony import, moduły i odnośniki widżetu")

// Version 1.2.1: ordinal positions, decimal comma and sharing preserve data.
var orderedHomeA = Record(); orderedHomeA.workspace = .home; orderedHomeA.title = "A"; orderedHomeA.created = Date(timeIntervalSinceReferenceDate: 1)
var orderedHomeB = Record(); orderedHomeB.workspace = .home; orderedHomeB.title = "B"; orderedHomeB.created = Date(timeIntervalSinceReferenceDate: 2)
var orderedWork = Record(); orderedWork.workspace = .work; orderedWork.title = "C"; orderedWork.created = .distantPast
let numbers = TaskOrder.numbers([orderedHomeB, orderedWork, orderedHomeA])
require(numbers[orderedHomeA.id] == 1 && numbers[orderedHomeB.id] == 2 && numbers[orderedWork.id] == 1, "Numeracja musi być oddzielna dla Domu i Pracy")
orderedHomeA.done = true; orderedHomeA.date = .distantFuture
require(TaskOrder.numbers([orderedWork, orderedHomeA, orderedHomeB]) == numbers, "Zmiana terminu i wykonanie zadania nie mogą zmieniać Lp.")
require(EstimateDecimal.parse("12,99") == 12.99 && EstimateDecimal.parse("2.5") == 2.5, "Kosztorys musi przyjmować przecinek i kropkę")
require(EstimateDecimal.parse("") == nil && EstimateDecimal.parse("-1") == nil && EstimateDecimal.parse("abc") == nil, "Niepoprawne liczby nie mogą zmieniać się w zero")
orderedHomeA.notes = "Zażółć gęślą jaźń\nDrugi wiersz"; orderedHomeA.important = "Ustalenia"
orderedHomeA.checkpoints = [Checkpoint(title: "Wykonany", done: true), Checkpoint(title: "Otwarty", done: false)]
let shared = NoteSharing.text(orderedHomeA)
require(shared.contains(orderedHomeA.notes) && shared.contains("☑ Wykonany") && shared.contains("☐ Otwarty"), "Udostępnianie musi zachować treść i stany podzadań")
let widgetNumbers = WidgetSnapshot.make(records: [orderedHomeB, orderedWork, orderedHomeA])
require(widgetNumbers.items.first(where: { $0.id == orderedHomeB.id })?.number == 2, "Widżet musi mieć taką samą numerację jak aplikacja")
print("PASS: numeracja Dom/Praca, kosztorys z przecinkiem, udostępnianie tekstu i numeracja widżetu")

require(WorkHours.count(year: 2028, month: 2) == 29 && WorkHours.count(year: 2026, month: 2) == 28, "Godziny muszą uwzględniać lata przestępne")
require(WorkHours.duration("22:00", "06:00") == 480 && WorkHours.duration("07:00", "15:30") == 510, "Praca nocna i połówki godzin muszą się zgadzać")
require(WorkHours.date("2026-02-29") == nil && WorkHours.clock("25:00") == nil, "Błędne daty i godziny muszą być odrzucane")
let hoursEntry = WorkHours(day: "2026-01-08", kind: "work", start: "07:00", end: "16:00", minutes: 450)
require(hoursEntry.valid && hoursEntry.recordID.uuidString == "45564852-0000-4000-8000-000020260108", "Identyfikator dnia musi zgadzać się z Windows")
let hoursRecord = hoursEntry.record()
let decodedHours = try JSONDecoder().decode(Record.self, from: JSONEncoder().encode(hoursRecord))
require(decodedHours.workHours == hoursEntry, "Kopia i synchronizacja muszą zachować godziny pracy")
var legacyHoursFree = try JSONSerialization.jsonObject(with: JSONEncoder().encode(hoursRecord)) as! [String: Any]
legacyHoursFree.removeValue(forKey: "workHours")
let legacyHoursRecord = try JSONDecoder().decode(Record.self, from: JSONSerialization.data(withJSONObject: legacyHoursFree))
require(legacyHoursRecord.workHours == nil, "Stare rekordy bez godzin muszą nadal działać")
print("PASS: godziny pracy, czas przez północ, lata przestępne, zgodność Windows, zapis i stare rekordy")

var describedDay = hoursEntry; describedDay.note = "Montaż kamer i pomiary\nZażółć gęślą jaźń"
let describedRecord = try JSONDecoder().decode(Record.self, from: JSONEncoder().encode(describedDay.record()))
require(describedRecord.workHours?.note == describedDay.note && describedRecord.workHours?.minutes == hoursEntry.minutes, "Opis dnia musi być zachowany bez zmiany godzin")
let oldHoursObject: [String: Any] = ["day": "2026-01-08", "kind": "work", "start": "07:00", "end": "16:00", "minutes": 450]
let oldHoursDecoded = try JSONDecoder().decode(WorkHours.self, from: JSONSerialization.data(withJSONObject: oldHoursObject))
require(oldHoursDecoded.note == nil && oldHoursDecoded.valid, "Stare dni bez opisu muszą nadal działać")
print("PASS: opcjonalny opis dnia, zgodność starszych wpisów i zachowanie liczby godzin")

var plannedTask = Record(); plannedTask.title = "Plan"; plannedTask.workspace = .work; plannedTask.hasDate = true
plannedTask.date = PlannerCalendar.date(year: 2026, month: 11, day: 12)!
plannedTask.reminderEnabled = true; plannedTask.reminderDate = PlannerCalendar.calendar.date(byAdding: .hour, value: 1, to: plannedTask.date)!
let sameDayPlan = PlannerCalendar.events(records: [plannedTask], workspace: .work)
require(sameDayPlan.count == 1 && sameDayPlan[0].deadline && sameDayPlan[0].reminder, "Termin i alarm tego samego dnia nie mogą dublować wpisu")
plannedTask.reminderDate = PlannerCalendar.calendar.date(byAdding: .day, value: -1, to: plannedTask.date)!
require(PlannerCalendar.events(records: [plannedTask], workspace: .work).count == 2, "Termin i alarm w różne dni muszą być oznaczone osobno")
require(PlannerCalendar.events(records: [plannedTask], workspace: .home).isEmpty, "Plan Pracy nie może trafiać do Domu")
require(PlannerCalendar.days(year: 2028, month: 2).filter(\.inMonth).count == 29, "Kalendarz musi uwzględniać 29 lutego")
plannedTask.done = true
require(PlannerCalendar.events(records: [plannedTask], workspace: .work).isEmpty, "Wykonany plan nie może pozostawać aktywny")
let widgetSetupRoute = WidgetRoute(url: WidgetRoute.url(action: "widget-settings", workspace: .work))
require(widgetSetupRoute?.action == "widget-settings", "Komunikat widżetu musi otwierać ustawienia połączenia")
let signedProfile: [String: Any] = ["Entitlements": ["com.apple.security.application-groups": ["group.pl.elektrovolt.serwis.kamil.TEAM", "group.unrelated", "group.pl.elektrovolt.serwis.kamil"]]]
let profileXML = try PropertyListSerialization.data(fromPropertyList: signedProfile, format: .xml, options: 0)
let wrappedProfile = Data([1,2,3]) + profileXML + Data([4,5,6])
let discovered = WidgetGroupResolver.identifiers(configured: "$(EV_APP_GROUP_ID)", profile: wrappedProfile)
require(discovered == ["group.pl.elektrovolt.serwis.kamil", "group.pl.elektrovolt.serwis.kamil.TEAM"], "Widżet musi odnaleźć grupę zmienioną przez podpis, pomijając obce grupy")
require(WidgetGroupResolver.identifiers(configured: nil, profile: Data([1,2,3])).isEmpty, "Brak profilu nie może tworzyć dostępu do grupy")
print("PASS: kalendarz, deduplikacja alarmu i terminu, moduły, lata przestępne, odnośnik ustawień i profil podpisu")

let networkDevices = [IPDevice(name: "Kamera 01", address: "192.168.10.11", mask: "/24", gateway: "192.168.10.1", note: "Elewacja"), IPDevice(name: "Rejestrator", address: "2001:db8::10", mask: "/64")]
let networkNotes = IPAddressPlan.compose(body: "Prywatne ustalenia klienta", devices: networkDevices)
let decodedNetworkPlan = IPAddressPlan.split(networkNotes)
require(decodedNetworkPlan.body == "Prywatne ustalenia klienta" && decodedNetworkPlan.devices.count == 2, "Adresacja musi zachować odrębne notatki i wszystkie urządzenia")
require(decodedNetworkPlan.devices[0].address == networkDevices[0].address && decodedNetworkPlan.devices[1].mask == "/64", "Adresy i prefiksy IPv4/IPv6 muszą przetrwać zapis")
let networkShare = IPAddressPlan.share(title: "Montaż CCTV", site: "Budowa A", devices: decodedNetworkPlan.devices)
require(networkShare.contains("Budowa A") && networkShare.contains("Kamera 01") && !networkShare.contains("Prywatne ustalenia"), "Udostępnianie adresacji nie może dołączać innych notatek zadania")
require(IPAddressPlan.compose(body: decodedNetworkPlan.body, devices: []) == decodedNetworkPlan.body, "Usunięcie adresacji musi zachować notatki")
let malformedNetwork = "--- Adresacja IP ---\nRęcznie wpisany tekst\n--- Koniec adresacji IP ---"
require(IPAddressPlan.split(malformedNetwork).body == malformedNetwork, "Nierozpoznany tekst nie może zostać usunięty")
let networkRecord = try JSONDecoder().decode(Record.self, from: JSONEncoder().encode({ var r = Record(); r.notes = networkNotes; return r }()))
require(IPAddressPlan.split(networkRecord.notes).devices.count == 2, "Kopia danych i synchronizacja muszą zachować adresację")
print("PASS: adresacja wielu urządzeń, osobne udostępnianie, kopia i zgodność notatek")

// EV 2.4.0: same icon identifiers as Windows, old records and history.
var iconTask = Record(); iconTask.title = "CCTV"; iconTask.workspace = .home; iconTask.iconID = "camera"
let iconRestored = try JSONDecoder().decode(Record.self, from: JSONEncoder().encode(iconTask))
require(iconRestored.iconID == "camera" && iconRestored.displayIcon == "video.fill", "Ikona musi przetrwać zapis")
require(TaskIcons.options.count == 514 && Set(TaskIcons.options.map(\.id)).count == 514, "Katalog 514 unikatowych ikon (z uniwersalną)")
var noIcon = try JSONSerialization.jsonObject(with: JSONEncoder().encode(iconTask)) as! [String: Any]; noIcon.removeValue(forKey: "iconID")
let legacyIcon = try JSONDecoder().decode(Record.self, from: JSONSerialization.data(withJSONObject: noIcon))
require(legacyIcon.iconID == nil, "Stary rekord nie wymaga ikony")
require(WidgetSnapshot.make(records: [iconTask]).items.first?.iconID == "camera", "Widżet zachowuje ikonę")
iconTask.done = true; var duplicate = iconTask; duplicate.id = UUID(); duplicate.kind = .work; duplicate.hasDate = true; iconTask.historyID = duplicate.id
require(HomeTaskHistory.records([iconTask, duplicate]).map(\.id) == [iconTask.id], "Historia nie dubluje zadań")
iconTask.done = false
require(HomeTaskHistory.records([iconTask, duplicate]).isEmpty, "Ponownie otwarte zadanie wraca do aktywnych")
print("PASS: ikony, zgodność wsteczna, historia domowa, widżet")

require(TaskIcons.options.filter { TaskIcons.pickerGroup(id: $0.id, workspace: .home, selected: nil) != nil }.count == 83, "Katalog domowy (bez ikon pracy)")
require(TaskIcons.options.filter { TaskIcons.pickerGroup(id: $0.id, workspace: .work, selected: nil) != nil }.count == 450, "Katalog pracy")
require(TaskIcons.pickerGroup(id: "pwp", workspace: .home, selected: nil) == nil && TaskIcons.pickerGroup(id: "pwp", workspace: .home, selected: "pwp") == "Dotychczasowa ikona", "Zachowanie starej ikony")
require(TaskIcons.pickerGroup(id: "home-laundry", workspace: .work, selected: nil) == nil, "Ikony domowe poza pracą")
print("PASS: oddzielne katalogi Dom i Praca")

let financeJSON = #"{"format":"ev-finance-import","version":1,"sourceName":"test.xlsx","entries":[{"id":"11111111-2222-4333-8444-555555555555","title":"Wypłata za 2026-10","kind":"salary","day":"2026-10-01","precision":"month","amountCents":933000,"note":"Test","source":"Test!A1","earnedMonth":"2026-10","category":"Wynagrodzenie"}]}"#
let financeRows = try FinanceImport.records(Data(financeJSON.utf8))
require(financeRows.count == 1 && financeRows[0].evFields["financeDay"]?.stringValue == "2026-10-01", "Wypłata musi należeć do wskazanego miesiąca")
require(financeRows[0].evFields["datePrecision"]?.stringValue == "month", "Import nie może udawać znanej daty dziennej")
let duplicateFinance = try FinanceImport.additions(financeRows, to: financeRows)
require(duplicateFinance.isEmpty, "Ponowny import nie może tworzyć duplikatów")
let badFinance = financeJSON.replacingOccurrences(of: "2026-10-01", with: "2026-02-30")
do { _ = try FinanceImport.records(Data(badFinance.utf8)); fatalError("Błędna data została przyjęta") } catch { }
print("PASS: finanse — miesiąc, źródło, duplikaty i walidacja daty")

require(financeRows[0].created.timeIntervalSince1970 == 1790812800, "Import musi mieć tę samą datę techniczną co Windows")

// 2.8.0 — przypomnienie z wyprzedzeniem (zgodne z Windows: deadlineTime, reminderLeadMinutes, reminderLeadUnit)
var leadTask = Record(); leadTask.kind = .task; leadTask.workspace = .work; leadTask.title = "Pomiar"; leadTask.hasDate = true
var leadCalendar = Calendar(identifier: .gregorian); leadCalendar.timeZone = TimeZone(identifier: "Europe/Warsaw")!
leadTask.date = leadCalendar.date(from: DateComponents(year: 2026, month: 12, day: 10, hour: 10, minute: 30))!
try! ReminderLead.apply(to: &leadTask, hasTime: true, lead: ReminderLead(amount: 2, unit: "h"), calendar: leadCalendar)
require(leadTask.evFields["deadlineTime"]?.stringValue == "10:30" && leadTask.evFields["reminderLeadMinutes"]?.integerValue == 120 && leadTask.evFields["reminderLeadUnit"]?.stringValue == "h", "Zapis wyprzedzenia jak w Windows")
require(leadTask.reminderDate == leadTask.date.addingTimeInterval(-7200) && ReminderLead(record: leadTask) == ReminderLead(amount: 2, unit: "h"), "Przypomnienie 2 godziny przed terminem")
require(ReminderLead.describe(leadTask) == "2 godz. przed terminem" && NoteSharing.text(leadTask).contains("godz. 10:30"), "Opis terminu z godziną")
do { var noTime = leadTask; try ReminderLead.apply(to: &noTime, hasTime: false, lead: ReminderLead(amount: 30, unit: "min"), calendar: leadCalendar); fatalError("Wyprzedzenie bez godziny terminu zostało przyjęte") } catch { }
var plain = leadTask; try! ReminderLead.apply(to: &plain, hasTime: false, lead: nil, calendar: leadCalendar)
require(plain.evFields["deadlineTime"] == nil && plain.evFields["reminderLeadMinutes"] == nil && leadCalendar.component(.hour, from: plain.date) == 12, "Termin bez godziny zapisany na 12:00")
let windowsLead = try! JSONDecoder().decode(EVJSONValue.self, from: Data(#"{"deadlineTime":"08:15","reminderLeadMinutes":45,"reminderLeadUnit":"min"}"#.utf8))
var leadFromWindows = Record(); leadFromWindows.ev = windowsLead
require(ReminderLead(record: leadFromWindows) == ReminderLead(amount: 45, unit: "min"), "Odczyt wyprzedzenia zapisanego w Windows")
print("PASS: termin z godziną i przypomnienie z wyprzedzeniem")

// 2.8.0 — Jadłospis i lista zakupów
var mealRandom = SeededGenerator(seed: 7)
let mealSlots = MealPlan.propose(using: &mealRandom)
require(mealSlots.count == 15, "Jadłospis: 5 dni × 3 posiłki")
for (meal, _) in MealPlan.meals {
    let ids = (0..<5).compactMap { mealSlots[MealPlan.slot($0, meal)] }
    require(Set(ids).count == 5 && ids.allSatisfy { MealPlan.dish($0)?.meal == meal }, "Bez powtórzeń posiłku w tygodniu: " + meal)
}
for _ in 0..<40 {
    let offers = MealPlan.substitutes(mealSlots, key: "2-lunch", using: &mealRandom)
    require((1...3).contains(offers.count) && Set(offers).count == offers.count && offers.allSatisfy { MealPlan.dish($0)?.meal == "lunch" && $0 != mealSlots["2-lunch"] }, "Do trzech zamienników tego samego posiłku")
}
require(MealPlan.planID("2026-11-30")?.uuidString == "4D45414C-0000-4000-8000-000020261130", "Identyfikator tygodnia jak w Windows")
require(MealPlan.addWeeks("2026-11-30", 1) == "2026-12-07" && MealPlan.date("2026-02-30") == nil, "Tygodnie jadłospisu")
let eggs = MealPlan.shopping(["0-breakfast": "b-jajecznica", "1-breakfast": "b-omlet"], people: 4).first { $0.name == "Jajka" }
require(eggs?.amount == 16 && eggs?.quantity == "16 szt.", "Składniki sumowane i skalowane dla rodziny")
require(MealPlan.quantityText(1250, unit: "g") == "1,3 kg" && MealPlan.quantityText(0.75, unit: "szt.") == "1 szt.", "Zaokrąglenia ilości jak w Windows")
let planRecord = MealPlan.planRecord(week: "2026-11-30", people: 5, slots: mealSlots, existing: nil)!
let planRoundTrip = try! JSONDecoder().decode(Record.self, from: try! JSONEncoder().encode(planRecord))
require(MealPlan.isPlan(planRoundTrip) && MealPlan.people(planRoundTrip) == 5 && MealPlan.slots(planRoundTrip) == mealSlots && planRoundTrip.isHomeModuleRecord, "Zapis jadłospisu")
let windowsPlan = try! JSONDecoder().decode(EVJSONValue.self, from: Data(#"{"entity":"homeMealPlan","week":"2026-11-30","people":3,"slots":{"0-lunch":"l-rosol","9-lunch":"x"}}"#.utf8))
var fromWindowsPlan = Record(); fromWindowsPlan.workspace = .home; fromWindowsPlan.kind = .note; fromWindowsPlan.ev = windowsPlan
require(MealPlan.people(fromWindowsPlan) == 3 && MealPlan.slots(fromWindowsPlan) == ["0-lunch": "l-rosol"], "Odczyt jadłospisu z Windows")
var milk = MealPlan.itemRecord(name: " Mleko ", quantity: "2 l", category: "Nabiał")
require(MealPlan.isItem(milk) && milk.title == "Mleko" && milk.isHomeModuleRecord, "Pozycja listy zakupów")
milk.done = true
require(MealPlan.shoppingText([milk, MealPlan.itemRecord(name: "Chleb", quantity: "", category: "Pieczywo")]) == "Lista zakupów — EV app\n\nPieczywo:\n☐ Chleb", "Udostępniany tekst listy pomija kupione")
require(Set(MealCatalog.dishes.map(\.id)).count == MealCatalog.dishes.count && MealCatalog.dishes.count == 47, "Katalog dań zgodny z Windows")
print("PASS: jadłospis, zamienniki i lista zakupów")

// 3.0 — budżet i płatności (zgodne z Windows: home-finance.js)
require(FinancePlan.addMonths("2026-01-31", 1, anchor: 31) == "2026-02-28" && FinancePlan.nextDue("2026-02-28", repeat: "monthly", anchor: 31) == "2026-03-31", "Płatność miesięczna trzyma dzień 31")
require(FinancePlan.nextDue("2026-11-30", repeat: "quarterly", anchor: 30) == "2027-02-28" && FinancePlan.nextDue("2024-02-29", repeat: "yearly", anchor: 29) == "2025-02-28" && FinancePlan.nextDue("2026-01-01", repeat: "once") == nil, "Powtarzanie płatności")
require(FinancePlan.daysBetween("2026-12-02", "2026-12-10") == 8 && FinancePlan.daysBetween("2026-12-02", "2026-11-30") == -2, "Dni do terminu")
var budgetSpend = Record(); budgetSpend.workspace = .home; budgetSpend.kind = .note
budgetSpend.ev = .object(["entity": .string("homeFinance"), "financeKind": .string("expense"), "financeDay": .string("2026-12-05"), "amountCents": .integer(85000), "financeCategory": .string("Transport")])
let budgetRec = FinancePlan.budgetRecord(existing: nil, monthlyLimit: 100000, categoryLimits: ["Transport": 20000, "Zdrowie": 0])
let bStatus = FinancePlan.budgetStatus([budgetRec, budgetSpend], month: "2026-12")
require(budgetRec.id == FinancePlan.budgetID && bStatus.level == .warn && bStatus.percent == 85 && bStatus.left == 15000 && bStatus.categories.count == 1 && bStatus.categories[0].level == .over, "Budżet: ostrzeżenie 80% i przekroczenie kategorii")
let windowsBudget = try! JSONDecoder().decode(EVJSONValue.self, from: Data(#"{"entity":"homeBudget","monthlyLimitCents":50000,"categoryLimits":{"Transport":10000}}"#.utf8))
var wb = Record(); wb.workspace = .home; wb.kind = .note; wb.ev = windowsBudget
require(FinancePlan.budgetStatus([wb], month: "2026-12").limit == 50000 && wb.isHomeModuleRecord, "Odczyt budżetu z Windows")
let payment = FinancePlan.paymentRecord(existing: nil, title: "Prąd", amount: 18050, dueDay: "2026-12-04", repeat: "monthly", remindDays: 2, category: "Dom i rachunki", notes: "")
require(FinancePlan.isPayment(payment) && payment.reminderEnabled && payment.isHomeModuleRecord, "Płatność z przypomnieniem")
let paid = FinancePlan.pay(payment, today: "2026-12-03")
require(paid.expense?.evFields["financeKind"]?.stringValue == "expense" && paid.expense?.evFields["amountCents"]?.integerValue == 18050 && paid.expense?.evFields["paymentID"]?.stringValue == payment.id.uuidString, "Zapłacone tworzy wydatek")
require(paid.updated.evFields["dueDay"]?.stringValue == "2027-01-04" && !paid.updated.done && paid.updated.evFields["lastPaidDay"]?.stringValue == "2026-12-03", "Kolejny termin po zapłacie")
let once = FinancePlan.pay(FinancePlan.paymentRecord(existing: nil, title: "Mandat", amount: 100, dueDay: "2026-12-04", repeat: "once", remindDays: 0, category: "Pozostałe", notes: ""), today: "2026-12-04")
require(once.updated.done && !once.updated.reminderEnabled, "Płatność jednorazowa zamyka się po zapłacie")
print("PASS: budżet i płatności")

// 3.1.1 — stałe wydatki i „Zapłacone” bez duplikatów (te same przypadki co tests/recurring-finance.test.cjs w Windows)
var overdue = FinancePlan.paymentRecord(existing: nil, title: "Odkurzacz tefal", amount: 7300, dueDay: "2026-05-10", repeat: "monthly", remindDays: 3, category: "Dom i rachunki", notes: "")
overdue.ev = .object(overdue.evFields.filter { $0.key != "startMonth" })
var paidRecords: [Record] = [overdue]; var paidDays: [String] = []
for _ in 0..<7 {
    let r = FinancePlan.pay(overdue, records: paidRecords, today: "2026-12-03")
    if let e = r.expense { paidRecords.append(e); paidDays.append(e.evFields["financeDay"]?.stringValue ?? "") }
    overdue = r.updated; paidRecords[0] = overdue
}
require(paidDays == ["2026-05-10", "2026-06-10", "2026-07-10", "2026-08-10", "2026-09-10", "2026-10-10", "2026-11-10"], "Zaległe terminy trafiają do swoich miesięcy, nie 7× do grudnia: \(paidDays)")
require(FinancePlan.str(overdue, "dueDay") == "2026-12-10" && FinancePlan.settle(overdue, records: paidRecords, period: "2026-11", today: "2026-12-03").expense == nil, "Drugi raz ten sam okres nie tworzy wydatku")
var netflix = Record(); netflix.workspace = .home; netflix.kind = .note; netflix.title = "Netflix"
netflix.ev = .object(["entity": .string("homeFinance"), "financeKind": .string("expense"), "financeDay": .string("2026-12-03"), "amountCents": .integer(3700), "datePrecision": .string("day"), "financeCategory": .string("Abonamenty")])
let template = FinancePlan.templateFrom(netflix, repeat: "monthly")
require(FinancePlan.isPayment(template) && !template.reminderEnabled && FinancePlan.str(template, "startMonth") == "2026-12" && FinancePlan.str(template, "dueDay") == "2027-01-03", "Stały wydatek z wpisu")
var linkedNetflix = netflix; var lf = linkedNetflix.evFields; lf["paymentID"] = .string(template.id.uuidString.lowercased()); lf["paymentPeriod"] = .string("2026-12"); linkedNetflix.ev = .object(lf)
require(FinancePlan.monthPlan([template, linkedNetflix], month: "2026-12").map(\.state) == ["added"], "Wpis z Windows (małe litery w paymentID) liczy się jako dodany")
require(FinancePlan.monthPlan([template, linkedNetflix], month: "2027-01").map(\.state) == ["pending"] && FinancePlan.monthPlan([template], month: "2026-11").isEmpty, "Stały wydatek w kolejnym miesiącu do wybrania")
let skipped = FinancePlan.skip(template, records: [template, linkedNetflix], month: "2026-12")
require(skipped.remove.map(\.id) == [linkedNetflix.id] && FinancePlan.monthPlan([skipped.updated], month: "2026-12").map(\.state) == ["skipped"], "Usuń z miesiąca")
require(FinancePlan.monthPlan([FinancePlan.unskip(skipped.updated, month: "2026-12")], month: "2026-12").map(\.state) == ["pending"], "Przywróć w miesiącu")
var dupA = netflix; dupA.id = UUID(); var dupB = netflix; dupB.id = UUID(); dupB.title = "netflix "
require(FinancePlan.duplicates([dupA, dupB, linkedNetflix]).count == 1 && FinancePlan.duplicates([dupA, dupB]).first?.extra.map(\.id) == [dupB.id], "Wykrywanie powtórzonych wydatków")
print("PASS: stałe wydatki")

// 3.0 — notatka miesiąca w godzinach pracy (wspólny zapis z Windows)
let monthNoteID = WorkMonthNote.id(year: 2026, month: 12)
require(monthNoteID.uuidString == "4D4F4E54-0000-4000-8000-000020261200", "ID notatki miesiąca jak w Windows")
let monthNote = WorkMonthNote.record(existing: nil, year: 2026, month: 12, monthName: "Grudzień", text: "Delegacja 3 dni")
require(monthNote.workspace == .work && monthNote.kind == .note && monthNote.evFields["month"]?.stringValue == "2026-12" && monthNote.isHomeModuleRecord, "Rekord notatki miesiąca ukryty na listach")
require(WorkMonthNote.text([monthNote], year: 2026, month: 12) == "Delegacja 3 dni" && WorkMonthNote.text([monthNote], year: 2026, month: 11).isEmpty, "Odczyt notatki miesiąca")
print("PASS: notatki do miesiąca")

// 3.0 — Excel 2007–2016 (.xlsx) i Excel 97–2003 (.xls) + analiza adresacji IP
for file in ["plan.xlsx", "plan.xls"] {
    let rows = try ExcelReader.firstSheet(try Data(contentsOf: URL(fileURLWithPath: "tests/fixtures/" + file)))
    require(rows.first == ["Urządzenie", "Adres IP", "Maska", "Brama", "Opis"], "Nagłówek z \(file): \(rows.first ?? [])")
    require(rows[1] == ["Kamera wejście", "192.168.1.10", "255.255.255.0", "192.168.1.1", "Hikvision zewnętrzna"], "Pierwszy wiersz z \(file): \(rows[1])")
    let devices = try IPAddressPlan.fromRows(rows)
    require(devices[0].name == "Kamera wejście" && devices[1].mask == "24" && IPAddressPlan.duplicates(devices)["192.168.1.10"]?.count == 2, "Import i powtórzenia z \(file)")
    if file == "plan.xls" {
        require(rows.count == 400 && rows[399][0].hasPrefix("Kamera 399 — żółć ĄĘŚ") && rows[399][2] == "402.5", "Duży plik .xls z CONTINUE i liczbami: \(rows.count) \(rows.last ?? [])")
    } else { require(rows.count == 5 && rows[4] == ["Switch PoE", "42", "", "", ""], "Ostatni wiersz .xlsx: \(rows.last ?? [])") }
}
var badExcel = false
do { _ = try ExcelReader.firstSheet(Data("to nie excel".utf8)) } catch { badExcel = true }
require(badExcel, "Nieprawidłowy plik Excel zgłasza błąd")
require(IPAddressPlan.validIP("10.0.0.1") && !IPAddressPlan.validIP("10.0.0.256") && !IPAddressPlan.validIP("10.0.01.1") && IPAddressPlan.maskOK("/24") && IPAddressPlan.maskOK("255.255.254.0") && !IPAddressPlan.maskOK("255.0.255.0"), "Walidacja IP i maski")
let probs = IPAddressPlan.problems([IPDevice(name: "A", address: "10.0.0.1"), IPDevice(name: "B", address: "10.0.0.1"), IPDevice(name: "C", address: "x", gateway: "1.1.1")])
require(probs.count == 4 && probs[0].text == "Adres powtarza się w wierszach 1, 2", "Lista problemów adresacji")
let noHeader = try IPAddressPlan.fromRows([["Kam", "10.0.0.5"]])
let swapped = try IPAddressPlan.fromRows([["Uwagi", "Adres IP", "Nazwa"], ["x", "10.0.0.9", "NVR"]])
require(noHeader[0].address == "10.0.0.5" && swapped[0].name == "NVR" && swapped[0].note == "x", "Import bez nagłówka i z przestawionymi kolumnami")
require(IPAddressPlan.csv([IPDevice(name: "Kamera \"A\"", address: "10.0.0.2")]) == "\"Urządzenie\";\"Adres IP\";\"Maska/prefiks\";\"Brama\";\"Opis\"\r\n\"Kamera \"\"A\"\"\";\"10.0.0.2\";\"\";\"\";\"\"", "Eksport CSV")
require(IPAddressPlan.csvRows("\u{FEFF}Nazwa;IP\r\n\"Kam;1\";10.0.0.1\r\n") == [["Nazwa", "IP"], ["Kam;1", "10.0.0.1"]], "Odczyt CSV")
print("PASS: Excel i adresacja IP")

// 3.0 — skaner kodów, mapa obiektów, widżet „Dziś”
require(CodeScan.parse("SN: ABC123") == CodeScan.Parsed(serial: "ABC123", model: nil), "Kod z etykietą SN")
require(CodeScan.parse("Model: DS-2CD2143\nS/N: DS123456") == CodeScan.Parsed(serial: "DS123456", model: "DS-2CD2143"), "Kod z modelem i numerem")
require(CodeScan.parse("  5901234123457 ").serial == "5901234123457", "Kod kreskowy")
var scannedDevice = Record(); scannedDevice.kind = .device; scannedDevice.title = "Kamera"; scannedDevice.serial = "abc123"
require(CodeScan.findDevice([scannedDevice], code: "SN:ABC123")?.id == scannedDevice.id, "Karta urządzenia po numerze seryjnym")
var mapSite = Record(); mapSite.kind = .site; mapSite.title = "Biuro"; mapSite.address = "Rynek 1, Kraków"
require(SiteMap.coordinate(mapSite) == nil && SiteMap.navigationURL(mapSite)?.absoluteString.contains("daddr=Rynek%201,%20Krak") == true, "Nawigacja po adresie")
mapSite = SiteMap.withCoordinate(mapSite, lat: 50.0617, lon: 19.9373)
require(SiteMap.coordinate(mapSite)?.lat == 50.0617 && SiteMap.navigationURL(mapSite, google: true)?.absoluteString == "https://www.google.com/maps/dir/?api=1&destination=50.061700,19.937300", "Nawigacja po współrzędnych")
let winGeo = try! JSONDecoder().decode(EVJSONValue.self, from: Data(#"{"geo":{"lat":52.2297,"lon":21.0122,"q":"Warszawa"}}"#.utf8))
var winSite = Record(); winSite.kind = .site; winSite.address = "Warszawa"; winSite.ev = winGeo
require(SiteMap.coordinate(winSite)?.lon == 21.0122, "Współrzędne z Windows")
winSite.address = "Gdańsk"
require(SiteMap.coordinate(winSite) == nil, "Zmiana adresu unieważnia współrzędne")
var todayDone = Record(); todayDone.kind = .task; todayDone.title = "Zrobione"; todayDone.done = true; todayDone.hasDate = true; todayDone.date = Date()
var todayOpen = Record(); todayOpen.kind = .task; todayOpen.title = "Na dziś"; todayOpen.hasDate = true; todayOpen.date = Date()
var late = Record(); late.kind = .task; late.title = "Zaległe"; late.hasDate = true; late.date = Date().addingTimeInterval(-3 * 86400)
let daySnap = WidgetSnapshot.make(records: [todayDone, todayOpen, late])
let day = daySnap.today(in: [.work])
require(day.done == 1 && day.open == 1 && day.overdue == 1 && abs(day.progress - 1.0 / 3.0) < 0.001, "Pierścień postępu dnia")
let oldSnap = try JSONDecoder().decode(WidgetSnapshot.self, from: Data(#"{"updated":0,"items":[]}"#.utf8))
require(oldSnap.doneToday == nil && oldSnap.today(in: [.home]).progress == 1, "Starsza kopia widżetu bez pola doneToday")
print("PASS: skaner, mapa, widżet Dziś")

// 3.1 — udostępnianie: adresacja IP jako czytelna lista, status i postęp checklisty
var ipShare = Record(); ipShare.kind = .task; ipShare.title = "CCTV"
ipShare.notes = IPAddressPlan.compose(body: "Opis prac", devices: [IPDevice(name: "KAM-01", address: "192.168.1.10", mask: "24", gateway: "192.168.1.1", note: "wejście")])
ipShare.evFields = ["taskStatus": .string("progress")]
let ipText = NoteSharing.text(ipShare)
require(!ipText.contains("--- Adresacja IP ---") && ipText.contains("1. KAM-01 — 192.168.1.10 /24, brama 192.168.1.1 (wejście)") && ipText.contains("Status: W toku") && ipText.contains("Opis prac"), "Czytelna adresacja IP w udostępnianiu: \(ipText)")
print("PASS: udostępnianie z adresacją IP")

// 3.2 — powtórzony tytuł dostaje numer #2, #3; ikony Pracy mają unikalne symbole i grupy RTV / SAT oraz Informatyka
var titled: [Record] = []
func addTitled(_ title: String, _ kind: RecordKind = .task, _ space: Workspace = .work) -> String {
    var r = Record(); r.title = title; r.kind = kind; r.workspace = space
    r.title = Record.uniqueTitle(r, among: titled); titled.append(r); return r.title
}
require(addTitled("Elektrozaczep Zambrów") == "Elektrozaczep Zambrów", "Pierwszy tytuł bez numeru")
require(addTitled("Elektrozaczep Zambrów") == "Elektrozaczep Zambrów#2", "Drugi tytuł #2")
require(addTitled("elektrozaczep zambrów") == "elektrozaczep zambrów#3", "Wielkość liter bez znaczenia")
require(addTitled("Elektrozaczep Zambrów#2") == "Elektrozaczep Zambrów#4", "Tytuł z numerem dostaje kolejny numer")
require(addTitled("Elektrozaczep Zambrów", .issue) == "Elektrozaczep Zambrów#5", "Usterki i zadania to jedna lista")
require(addTitled("Elektrozaczep Zambrów", .site) == "Elektrozaczep Zambrów", "Inny rodzaj bez numeru")
require(addTitled("Elektrozaczep Zambrów", .task, .home) == "Elektrozaczep Zambrów", "Inny moduł bez numeru")
let workIcons = TaskIcons.options.filter { !$0.id.hasPrefix("home-") }
require(Set(workIcons.map(\.symbol)).count == workIcons.count, "Każda ikona Pracy ma własny symbol")
require(TaskIcons.options.contains { TaskIcons.pickerGroup(id: $0.id, workspace: .work, selected: nil) == "RTV / SAT" }, "Grupa RTV / SAT")
require(TaskIcons.options.contains { TaskIcons.pickerGroup(id: $0.id, workspace: .work, selected: nil) == "Informatyka i sieci" }, "Grupa Informatyka")
require(TaskIcons.pickerGroup(id: "camera", workspace: .home, selected: nil) == nil && TaskIcons.pickerGroup(id: "router", workspace: .home, selected: nil) == nil, "Dom bez ikon pracy")
require(TaskIcons.pickerCategories(workspace: .work).allSatisfy { cat in cat == "Dotychczasowa ikona" || TaskIcons.options.contains { TaskIcons.pickerGroup(id: $0.id, workspace: .work, selected: nil) == cat } }, "Każda kategoria Pracy ma ikony")
print("PASS: numerowanie tytułów, katalog ikon 3.2")
