import SwiftUI
import UIKit

struct DetailView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    let id: UUID
    @State private var editing: Record?
    @State private var deleting = false
    @Environment(\.openURL) private var openURL
    @State private var share: SharedContent?
    @State private var reporting = false
    var body: some View {
        Group {
            if let entry = store.record(id) {
                List {
                    Section {
                        Label((store.taskNumber(entry.id).map { "\($0). " } ?? "") + entry.title, systemImage: entry.displayIcon).font(BrandFont.title2.bold())
                        Text("\(entry.workspace.rawValue) · \(entry.kind.rawValue)").foregroundStyle(.secondary)
                        if entry.isCompleted { Label("Wykonane", systemImage: "checkmark.circle.fill").foregroundStyle(Workspace.work.readableAccent) }
                        if !entry.isHomeTask { Label(entry.industry, systemImage: industrySymbol(entry.industry)).font(BrandFont.subheadline).foregroundStyle(entry.workspace.readableAccent) }
                        if entry.siteID != nil && !entry.isHomeTask { Label(store.name(entry.siteID), systemImage: "building.2") }
                        if let deviceID = entry.deviceID, !entry.isHomeTask { Label(store.name(deviceID), systemImage: "cpu") }
                        if let folderID = entry.folderID, !entry.isHomeTask { Label(store.name(folderID), systemImage: "folder") }
                        if entry.isAction { LabeledContent("Status") { StatusLabel(entry: entry) } }
                        if entry.hasDate { LabeledContent("Termin", value: entry.date.formatted(date: .abbreviated, time: .omitted) + (entry.evFields["deadlineTime"]?.stringValue.map { ", godz. " + $0 } ?? "")) }
                        if entry.reminderEnabled && !entry.done { LabeledContent("Przypomnienie", value: entry.reminderDate.formatted(date: .abbreviated, time: .shortened) + (ReminderLead.describe(entry).map { " (" + $0 + ")" } ?? "")) }
                        if entry.isAction || entry.kind == .work {
                            if entry.workspace == .home && !entry.isHomeTask { LabeledContent("Wykonawca", value: entry.service ? "Wymaga serwisanta" : "Mogę wykonać sam") }
                            LabeledContent("Pilność", value: entry.urgency)
                        }
                        if !entry.address.isEmpty { LabeledContent("Adres", value: entry.address) }
                        if !entry.model.isEmpty { LabeledContent("Model", value: entry.model) }
                        if !entry.serial.isEmpty { LabeledContent("Numer seryjny", value: entry.serial) }
                        if let ip = DeviceIP.entry(for: entry, in: store.records) {
                            LabeledContent("Adres IP", value: ip.address + (ip.mask.isEmpty ? "" : " / " + ip.mask) + (ip.gateway.isEmpty ? "" : ", brama " + ip.gateway))
                        }
                    }
                    if !entry.important.isEmpty { Section { Label("Ważne informacje", systemImage: "pin.fill").font(BrandFont.headline).foregroundStyle(.orange); Text(entry.important).textSelection(.enabled) } }
                    if !IPAddressPlan.split(entry.notes).body.isEmpty { Section("Opis i notatki") { Text(IPAddressPlan.split(entry.notes).body).textSelection(.enabled) } }
                    if !IPAddressPlan.split(entry.notes).devices.isEmpty {
                        IPAddressPlanSection(entry: entry, site: entry.siteID.map { store.name($0) }) { text in share = SharedContent(items: [text]) }
                    }
                    if entry.kind == .task && !entry.checkpoints.isEmpty { Section("Checklista zadania · \(entry.checkpoints.filter(\.done).count)/\(entry.checkpoints.count)") {
                        ForEach(entry.checkpoints) { point in
                            Button { store.toggleCheckpoint(recordID: entry.id, checkpointID: point.id) } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: point.done ? "checkmark.circle.fill" : "circle").foregroundStyle(point.done ? Workspace.work.readableAccent : entry.workspace.readableAccent)
                                    Text(point.title).strikethrough(point.done).foregroundStyle(.primary)
                                    Spacer()
                                }.padding(.vertical, 4)
                            }
                        }
                    } }
                    if entry.kind == .inspection { Section("Checklista") {
                        ForEach(entry.checkpoints) { point in Button { store.toggleCheckpoint(recordID: entry.id, checkpointID: point.id) } label: {
                            HStack { Image(systemName: point.done ? "checkmark.circle.fill" : "circle"); VStack(alignment: .leading, spacing: 4) { Text(point.title); Text(point.service ? "Wymaga serwisanta" : "Mogę wykonać sam").font(BrandFont.caption).foregroundStyle(.secondary) } }.foregroundStyle(point.done ? Workspace.work.readableAccent : Color.primary)
                        } }
                        if entry.checkpoints.isEmpty { Text("Dodaj punkty w edycji przeglądu.").foregroundStyle(.secondary) }
                        if entry.repeatMonths > 0 { Text("Powtarzanie co \(entry.repeatMonths) mies.").font(BrandFont.footnote) }
                    } }
                    if entry.kind == .estimate { Section("Materiały i robocizna") {
                        ForEach(entry.costs) { line in VStack(alignment: .leading, spacing: 5) { Text(line.title).font(BrandFont.headline); Text("\(line.labor ? "Robocizna" : "Materiał") · \(line.quantity.formatted()) \(line.unit) × \(currency(line.price))").font(BrandFont.caption); Text(currency(line.total)) } }
                        LabeledContent("Netto", value: currency(entry.net)); LabeledContent("VAT \(entry.vat.formatted())%", value: currency(entry.gross - entry.net)); LabeledContent("Brutto", value: currency(entry.gross)).font(BrandFont.headline)
                    } }
                    if !entry.attachments.isEmpty {
                        Section("Załączniki") {
                            ForEach(entry.attachments) { attachment in
                                Button { do { share = SharedContent(items: [try store.exportAttachment(attachment)]) } catch { store.error = error.localizedDescription } } label: { Label(attachment.name, systemImage: "paperclip") }
                            }
                        }
                    }
                    if !entry.photoIDs.isEmpty { Section("Zdjęcia") { PhotoGrid(ids: entry.photoIDs) } }
                    if entry.kind == .folder { folderContent(entry) }
                    if entry.kind == .site && entry.workspace == .work {
                        Section("Narzędzia obiektu") {
                            Button { reporting = true } label: { Label("Raport dla klienta (PDF z podpisem)", systemImage: "signature") }.accessibilityIdentifier("client-report")
                            if !entry.address.isEmpty || SiteMap.coordinate(entry) != nil {
                                Button { if let url = SiteMap.navigationURL(entry) { openURL(url) } } label: { Label("Nawiguj do obiektu", systemImage: "location.fill") }
                            }
                            NavigationLink { SitesMapView(focus: entry.id) } label: { Label("Pokaż na mapie obiektów", systemImage: "map") }
                        }
                    }
                    if entry.kind == .device {
                        let history = store.records.filter { $0.id != entry.id && $0.deviceID == entry.id }.sorted { ($0.hasDate ? $0.date : $0.created) > ($1.hasDate ? $1.date : $1.created) }
                        Section("Historia serwisu · \(history.count)") {
                            if history.isEmpty { Text("Brak wpisów serwisowych. Zgłoś usterkę lub dodaj wykonaną pracę.").foregroundStyle(.secondary) }
                            ForEach(history) { child in
                                NavigationLink { DetailView(id: child.id) } label: {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text((child.hasDate ? child.date : child.created).formatted(date: .numeric, time: .omitted) + " · " + child.kind.rawValue).font(BrandFont.caption).foregroundStyle(.secondary)
                                        RecordRow(entry: child)
                                    }
                                }
                            }
                            Button { createLinked(.task, entry) } label: { Label("Dodaj zadanie dla urządzenia", systemImage: "checklist") }
                            Button { createLinked(.work, entry) } label: { Label("Wpis serwisowy (wykonana praca)", systemImage: "wrench.and.screwdriver") }
                        }
                    }
                    if entry.kind == .site { Section("Powiązane wpisy") {
                        ForEach(store.records.filter { $0.id != entry.id }.filter { $0.siteID == entry.id }) { child in NavigationLink { DetailView(id: child.id) } label: { RecordRow(entry: child) } }
                    } }
                    if entry.kind == .site || entry.kind == .device {
                        Section("Dodaj dokumentację") {
                            if entry.kind == .site { Button { createLinked(.device, entry) } label: { Label("Dodaj urządzenie", systemImage: "cpu") } }
                            Button { createLinked(.task, entry) } label: { Label("Dodaj zadanie", systemImage: "plus.circle") }
                            Button { createLinked(.note, entry) } label: { Label("Dodaj notatkę i zdjęcia", systemImage: "camera") }
                            Button { createLinked(.estimate, entry) } label: { Label("Dodaj kosztorys", systemImage: "plus.forwardslash.minus") }
                        }
                    }
                    Section {
                        if entry.isAction {
                            Button { share = SharedContent(items: [NoteSharing.text(entry)] + entry.photoIDs.map { store.photoURL($0) as Any }) } label: { Label("Udostępnij zadanie", systemImage: "square.and.arrow.up") }.accessibilityIdentifier("share-task")
                            Button { if let url = NoteSharing.mailURL(entry) { openURL(url) } } label: { Label("Wyślij e-mailem", systemImage: "envelope") }
                        }
                        if !entry.isAction && (entry.kind == .note || !entry.notes.isEmpty || !entry.important.isEmpty) {
                            Button { share = SharedContent(items: [NoteSharing.text(entry)]) } label: { Label("Udostępnij notatkę", systemImage: "square.and.arrow.up") }
                            if !entry.photoIDs.isEmpty {
                                Button { share = SharedContent(items: [NoteSharing.text(entry)] + entry.photoIDs.map { store.photoURL($0) as Any }) } label: { Label("Udostępnij notatkę ze zdjęciami", systemImage: "photo.on.rectangle") }
                            }
                        }
                        Button { editing = entry } label: { Label("Edytuj wpis / dodaj zdjęcia", systemImage: "pencil") }
                        if entry.isAction && !entry.done { Button { store.toggle(entry) } label: { Label("Oznacz jako wykonane", systemImage: "checkmark.circle") } }
                        if let target = entry.isAction && entry.done ? entry : (entry.kind == .work ? store.records.first(where: { $0.historyID == entry.id && $0.done && $0.isAction }) : nil) {
                            Button { let reopened = store.reopen(target.id, status: "open"); if reopened && entry.kind == .work { dismiss() } } label: { Label("Przywróć: Do zrobienia", systemImage: "arrow.uturn.backward.circle") }.accessibilityIdentifier("reopen-open")
                            Button { let reopened = store.reopen(target.id, status: "progress"); if reopened && entry.kind == .work { dismiss() } } label: { Label("Przywróć: W toku", systemImage: "clock.arrow.circlepath") }.accessibilityIdentifier("reopen-progress")
                        }
                        Button { do { let included = entry.kind == .folder ? [entry] + store.records.filter { $0.folderID == entry.id && [.work, .note, .estimate].contains($0.kind) } : [entry]; share = SharedContent(items: [try PDFReport.make(included, store: store)]) } catch { store.error = error.localizedDescription } } label: { Label("Eksportuj PDF", systemImage: "square.and.arrow.up") }
                        Button(role: .destructive) { deleting = true } label: { Label("Usuń wpis", systemImage: "trash") }
                    }
                }.navigationTitle(entry.kind.rawValue).navigationBarTitleDisplayMode(.inline)
                    .confirmationDialog("Usunąć „\(entry.title)”?", isPresented: $deleting, titleVisibility: .visible) {
                        Button("Usuń wpis", role: .destructive) { store.delete(entry); if store.record(id) == nil { dismiss() } }
                    } message: { Text("Usunięcie wpisu jest trwałe. Kopia zapasowa pozwala odtworzyć wcześniejsze dane.") }
            } else { ContentUnavailableView("Wpis nie istnieje", systemImage: "doc.questionmark") }
        }
        .toolbar {
            if let entry = store.record(id), entry.isAction || entry.kind == .note || !entry.notes.isEmpty || !entry.important.isEmpty {
                ToolbarItem(placement: .primaryAction) {
                    Button { share = SharedContent(items: [NoteSharing.text(entry)]) } label: { Label(entry.isAction ? "Udostępnij zadanie" : "Udostępnij notatkę", systemImage: "square.and.arrow.up") }
                }
            }
        }
        .sheet(item: $editing) { EditorView(initial: $0) }
        .sheet(item: $share) { ShareSheet(items: $0.items) }
        .sheet(isPresented: $reporting) { ClientReportView(siteID: id) }
    }
    @ViewBuilder private func folderContent(_ folder: Record) -> some View {
        Section("Dodaj do folderu") {
            Button { create(.work, folder) } label: { Label("Wykonana praca", systemImage: "checkmark.seal") }
            Button { create(.estimate, folder) } label: { Label("Dodaj kosztorys", systemImage: "plus.forwardslash.minus") }
            Button { create(.note, folder) } label: { Label("Notatka, ważne informacje i zdjęcia", systemImage: "note.text.badge.plus") }
        }
        let children = store.records.filter { $0.folderID == folder.id && [.work, .note, .estimate].contains($0.kind) }.sorted { $0.created > $1.created }
        Section("Prace i notatki") {
            if children.isEmpty { Text("Folder jest gotowy. Dodaj pierwszą pracę lub notatkę.").foregroundStyle(.secondary) }
            ForEach(children) { child in NavigationLink { DetailView(id: child.id) } label: { RecordRow(entry: child) } }
        }
        let important = children.filter { !$0.important.isEmpty }
        if !important.isEmpty { Section("Ważne ustalenia z wpisów") { ForEach(important) { entry in VStack(alignment: .leading, spacing: 6) { Text(entry.title).font(BrandFont.headline); Text(entry.important) } } } }
        let photos = Array(Set(children.flatMap(\.photoIDs))).sorted()
        if !photos.isEmpty { Section("Zdjęcia z budowy") { PhotoGrid(ids: photos) } }
    }
    private func createLinked(_ kind: RecordKind, _ parent: Record) {
        var entry = Record(); entry.kind = kind; entry.workspace = parent.workspace
        entry.siteID = parent.kind == .site ? parent.id : parent.siteID
        entry.deviceID = parent.kind == .device ? parent.id : nil
        entry.industry = parent.industry
        if kind == .work { entry.done = true; entry.hasDate = true }
        editing = entry
    }
    private func create(_ kind: RecordKind, _ folder: Record) { var entry = Record(); entry.kind = kind; entry.done = kind == .work; entry.hasDate = true; entry.workspace = folder.workspace; entry.siteID = folder.siteID; entry.folderID = folder.id; entry.industry = folder.industry; editing = entry }
}
struct PhotoGrid: View {
    @EnvironmentObject private var store: Store
    let ids: [String]
    @State private var selected: SharedFile?
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 120))], spacing: 10) {
            ForEach(ids, id: \.self) { name in
                if let image = UIImage(contentsOfFile: store.photoURL(name).path) {
                    Button { selected = SharedFile(url: store.photoURL(name)) } label: { Image(uiImage: image).resizable().scaledToFill().frame(height: 130).clipped().clipShape(RoundedRectangle(cornerRadius: 12)) }.accessibilityLabel("Otwórz i udostępnij zdjęcie")
                }
            }
        }.sheet(item: $selected) { ShareSheet(items: [$0.url]) }
    }
}
struct SharedFile: Identifiable { let id = UUID(); let url: URL }
struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: items, applicationActivities: nil) }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
