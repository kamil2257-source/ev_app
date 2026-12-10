import SwiftUI
import QuickLook
import UniformTypeIdentifiers

/// Praca → Manuals: instrukcje urządzeń i konfiguracji z dowolnymi plikami (PDF, JPEG i inne), w oryginalnej jakości.
/// Dane: Praca/Notatka, ev {entity: workManual, manualCategory, manufacturer, attachments} — te same co w Windows.
enum Manuals {
    static let categories = ["Elektryka", "Teletechnika", "CCTV", "Sieci", "Informatyka", "RTV / SAT", "Automatyka", "SSWiN", "Kontrola dostępu", "Ochrona ppoż.", "Inne"]
    static func isManual(_ r: Record) -> Bool { r.workspace == .work && r.evFields["entity"]?.stringValue == "workManual" }
    static func all(_ records: [Record]) -> [Record] { records.filter(isManual).sorted { $0.title.localizedCompare($1.title) == .orderedAscending } }
    static func category(_ r: Record) -> String { r.evFields["manualCategory"]?.stringValue ?? "Inne" }
    static func manufacturer(_ r: Record) -> String { r.evFields["manufacturer"]?.stringValue ?? "" }
    static func symbol(_ name: String) -> String {
        switch (name as NSString).pathExtension.lowercased() {
        case "pdf": return "doc.richtext"
        case "jpg", "jpeg", "png", "heic", "gif", "webp", "bmp", "tif", "tiff": return "photo"
        case "zip", "rar", "7z": return "doc.zipper"
        case "xls", "xlsx", "csv": return "tablecells"
        case "doc", "docx", "txt", "rtf": return "doc.text"
        case "mp4", "mov": return "film"
        default: return "doc"
        }
    }
    static func symbol(record: Record, category: String) -> String {
        if let id = record.iconID, let option = TaskIcons.options.first(where: { $0.id == id }) { return option.availableSymbol }
        return categorySymbol(category)
    }
    static func categorySymbol(_ c: String) -> String {
        switch c { case "CCTV": return "video.fill"; case "Sieci": return "network"; case "Informatyka": return "desktopcomputer"; case "RTV / SAT": return "tv"; case "Inne": return "folder.fill"; default: return industrySymbol(c) }
    }
}

struct ManualsView: View {
    @EnvironmentObject private var store: Store
    @State private var query = ""
    @State private var category = "Wszystkie"
    @State private var editing: Record?
    var body: some View {
        let all = Manuals.all(store.records)
        let shown = all.filter { r in
            (category == "Wszystkie" || Manuals.category(r) == category) &&
            (query.isEmpty || ([r.title, r.notes, Manuals.manufacturer(r), Manuals.category(r)] + r.attachments.map(\.name)).joined(separator: " ").localizedCaseInsensitiveContains(query))
        }
        List {
            Section {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(["Wszystkie"] + Manuals.categories, id: \.self) { c in
                            let count = c == "Wszystkie" ? all.count : all.filter { Manuals.category($0) == c }.count
                            Button { category = c } label: {
                                Text(count > 0 ? "\(c) · \(count)" : c).font(BrandFont.subheadline)
                                    .padding(.horizontal, 12).padding(.vertical, 7)
                                    .background(Capsule().fill(category == c ? Workspace.work.color : Color.white.opacity(0.08)))
                                    .foregroundStyle(category == c ? Color.black : Color.primary)
                            }.buttonStyle(.plain)
                        }
                    }.padding(.vertical, 4)
                }
            }.listRowBackground(Color.clear)
            if shown.isEmpty {
                EmptyViewCard(title: all.isEmpty ? "Brak instrukcji" : "Nic nie pasuje", text: all.isEmpty ? "Dodaj instrukcję urządzenia lub konfiguracji i dołącz pliki: PDF, zdjęcia, schematy." : "Zmień kategorię lub wyszukiwane słowo.")
                    .listRowBackground(Color.clear)
            }
            ForEach(shown) { r in
                NavigationLink { ManualDetailView(id: r.id) } label: { ManualRow(record: r) }
                    .listRowBackground(GlassRowBackground())
            }
        }
        .scrollContentBackground(.hidden)
        .background(EVBackground(workspace: .work))
        .searchable(text: $query, prompt: "Szukaj: urządzenie, producent, plik")
        .navigationTitle("Manuals")
        .toolbar { ToolbarItem(placement: .primaryAction) { Button { editing = newManual() } label: { Label("Nowa instrukcja", systemImage: "plus") }.accessibilityIdentifier("manual-new") } }
        .sheet(item: $editing) { ManualEditor(initial: $0) }
    }
    private func newManual() -> Record {
        var r = Record(); r.workspace = .work; r.kind = .note
        r.evFields = ["entity": .string("workManual"), "manualCategory": .string(category == "Wszystkie" ? "CCTV" : category), "manufacturer": .string("")]
        return r
    }
}

private struct ManualRow: View {
    let record: Record
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: Manuals.symbol(record: record, category: Manuals.category(record))).font(.title3).foregroundStyle(Workspace.work.readableAccent)
                .frame(width: 40, height: 40).background(RoundedRectangle(cornerRadius: 11).fill(Workspace.work.color.opacity(0.16)))
            VStack(alignment: .leading, spacing: 3) {
                Text(record.title).font(BrandFont.headline).lineLimit(2)
                Text([Manuals.manufacturer(record), Manuals.category(record)].filter { !$0.isEmpty }.joined(separator: " · ")).font(BrandFont.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Label("\(record.attachments.count)", systemImage: "paperclip").font(BrandFont.caption).foregroundStyle(.secondary)
        }.padding(.vertical, 4)
    }
}

struct ManualDetailView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    let id: UUID
    @State private var preview: URL?
    @State private var share: SharedFile?
    @State private var editing: Record?
    @State private var confirmDelete = false
    var body: some View {
        Group {
            if let r = store.record(id) {
                List {
                    Section {
                        if !Manuals.manufacturer(r).isEmpty { LabeledContent("Producent / model", value: Manuals.manufacturer(r)) }
                        LabeledContent("Kategoria", value: Manuals.category(r))
                        if !r.notes.isEmpty { Text(r.notes).textSelection(.enabled) }
                    }
                    Section("Pliki · \(r.attachments.count)") {
                        if r.attachments.isEmpty { Text("Brak plików. Użyj „Edytuj”, aby dodać pliki.").foregroundStyle(.secondary) }
                        ForEach(r.attachments) { a in
                            HStack {
                                Button { open(a) } label: { Label(a.name, systemImage: Manuals.symbol(a.name)).lineLimit(2) }
                                Spacer()
                                Button { do { share = SharedFile(url: try store.exportAttachment(a)) } catch { store.error = error.localizedDescription } } label: { Image(systemName: "square.and.arrow.up") }
                                    .accessibilityLabel("Udostępnij lub zapisz plik")
                            }.buttonStyle(.borderless)
                        }
                    }
                    Section { Button("Usuń instrukcję", role: .destructive) { confirmDelete = true } }
                }
                .navigationTitle(r.title).navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .primaryAction) { Button("Edytuj") { editing = r } } }
                .confirmationDialog("Usunąć instrukcję „\(r.title)” razem z plikami?", isPresented: $confirmDelete, titleVisibility: .visible) {
                    Button("Usuń", role: .destructive) { store.delete(r); dismiss() }
                }
            } else { Text("Instrukcja została usunięta.").foregroundStyle(.secondary) }
        }
        .scrollContentBackground(.hidden).background(EVBackground(workspace: .work))
        .quickLookPreview($preview)
        .sheet(item: $share) { ShareSheet(items: [$0.url]) }
        .sheet(item: $editing) { ManualEditor(initial: $0) }
    }
    private func open(_ a: EVAttachment) { do { preview = try store.exportAttachment(a) } catch { store.error = error.localizedDescription } }
}

struct ManualEditor: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    let initial: Record
    @State private var draft: Record
    @State private var category: String
    @State private var manufacturer: String
    @State private var importing = false
    @State private var message: String?
    init(initial: Record) {
        self.initial = initial
        _draft = State(initialValue: initial)
        _category = State(initialValue: Manuals.category(initial))
        _manufacturer = State(initialValue: Manuals.manufacturer(initial))
    }
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Nazwa, np. Rejestrator Hikvision DS-7608 — konfiguracja", text: $draft.title, axis: .vertical).accessibilityIdentifier("manual-title")
                    Picker("Kategoria", selection: $category) { ForEach(Manuals.categories, id: \.self) { Text($0).tag($0) } }
                    TextField("Producent / model", text: $manufacturer)
                    NavigationLink {
                        TaskIconPickerList(selection: $draft.iconID, workspace: .work, automaticTitle: "Według kategorii", automaticSymbol: Manuals.categorySymbol(category))
                    } label: { Label(TaskIcons.options.first(where: { $0.id == draft.iconID })?.title ?? "Ikona: według kategorii", systemImage: Manuals.symbol(record: draft, category: category)) }
                        .accessibilityIdentifier("manual-icon")
                    TextField("Opis, np. hasła domyślne, kolejność konfiguracji", text: $draft.notes, axis: .vertical).lineLimit(3...12)
                }
                Section {
                    ForEach(draft.attachments) { a in
                        HStack {
                            Label(a.name, systemImage: Manuals.symbol(a.name)).lineLimit(2)
                            Spacer()
                            Button(role: .destructive) { draft.attachments.removeAll { $0.id == a.id } } label: { Image(systemName: "trash") }.buttonStyle(.borderless)
                        }
                    }
                    Button { importing = true } label: { Label("Dodaj pliki (PDF, JPEG i inne)", systemImage: "paperclip.badge.ellipsis") }
                } header: { Text("Pliki") } footer: { Text("Pliki zachowują oryginalną jakość i nazwę. Synchronizują się z wersją Windows.") }
                if let message { Section { Text(message).foregroundStyle(.red) } }
            }
            .navigationTitle(store.record(initial.id) == nil ? "Nowa instrukcja" : "Edytuj instrukcję").navigationBarTitleDisplayMode(.inline)
            .fileImporter(isPresented: $importing, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
                do { for url in try result.get() { draft.attachments.append(try store.addAttachment(url)) } } catch { message = error.localizedDescription }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Anuluj") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Zapisz") { save() }.bold().accessibilityIdentifier("manual-save") }
            }
        }.tint(Workspace.work.readableAccent)
    }
    private func save() {
        draft.title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !draft.title.isEmpty else { message = "Podaj nazwę instrukcji."; return }
        var f = draft.evFields
        f["entity"] = .string("workManual"); f["manualCategory"] = .string(category)
        f["manufacturer"] = .string(manufacturer.trimmingCharacters(in: .whitespacesAndNewlines))
        draft.evFields = f
        let ok = store.record(initial.id) == nil ? store.save(draft) : store.saveEdited(draft, original: initial)
        if ok { dismiss() } else { message = store.error ?? "Nie zapisano instrukcji." }
    }
}
