import SwiftUI
import PhotosUI
import UIKit
import UniformTypeIdentifiers

struct EditorView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var ipDevices: [IPDevice]
    @State private var scanning = false
    @State private var draft: Record
    @State private var selectedPhotos: [PhotosPickerItem] = []
    @State private var importingFiles = false
    @State private var camera = false
    @State private var photoBusy = false
    @State private var saveBusy = false
    @State private var localError: String?
    @State private var deadlineHasTime: Bool
    @State private var reminderLead: Bool
    @State private var leadAmount: Int
    @State private var leadUnit: String
    private let original: Record
    init(initial: Record) {
        original = initial
        let plan = IPAddressPlan.split(initial.notes)
        var value = initial; value.notes = plan.body
        _draft = State(initialValue: value)
        _ipDevices = State(initialValue: plan.devices)
        let lead = ReminderLead(record: initial)
        _deadlineHasTime = State(initialValue: initial.evFields["deadlineTime"]?.stringValue != nil)
        _reminderLead = State(initialValue: lead != nil)
        _leadAmount = State(initialValue: lead?.amount ?? 30)
        _leadUnit = State(initialValue: lead?.unit ?? "min")
    }
    var body: some View {
        NavigationStack { observedForm }
    }

    // Opaque return types let the compiler check each section independently.
    private var observedForm: some View {
        presentedForm
            .onChange(of: draft.siteID) { _, value in reconcileSite(value) }
            .onChange(of: draft.deviceID) { _, value in selectDevice(value) }
            .onChange(of: draft.folderID) { _, value in selectFolder(value) }
            .onChange(of: selectedPhotos) { _, items in Task { await loadPhotos(items) } }
            .fileImporter(isPresented: $importingFiles, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
                do { for url in try result.get() { draft.attachments.append(try store.addAttachment(url)) } }
                catch { localError = error.localizedDescription }
            }
            .sheet(isPresented: $camera) { CameraPicker(onImage: addCameraPhoto) }
            .sheet(isPresented: $scanning) {
                CodeScannerSheet(title: "Skanuj numer seryjny") { code in
                    let parsed = CodeScan.parse(code)
                    draft.serial = parsed.serial
                    if draft.model.isEmpty, let model = parsed.model { draft.model = model }
                }
            }
    }

    private var presentedForm: some View {
        editorForm
            .navigationTitle(editorTitle)
            .scrollDismissesKeyboard(.interactively)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { editorToolbar }
            .tint(draft.workspace.readableAccent)
            .interactiveDismissDisabled(isBusy)
    }

    private var editorForm: some View {
        Form {
            identitySection
            Section {
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Button { camera = true } label: { Label("Zrób zdjęcie do tego wpisu", systemImage: "camera.fill") }.disabled(photoBusy)
                }
            }
            iconSection
            if draft.isAction {
                Section("Status / kolor ikony") {
                    Picker("Status", selection: $draft.taskStatus) {
                        Text("Niebieski · Do zrobienia").tag("open")
                        Text("Bursztynowy · W toku").tag("progress")
                        Text("Czerwony · Zablokowane").tag("blocked")
                        if draft.done { Text("Zielony · Wykonane").tag("done") }
                    }
                }
            }
            organizationSection
            scheduleSection
            taskChecklistSection
            Group { ipAddressSection; notesSection }
            importantSection
            inspectionSection
            estimateSection
            photosSection
            Section("Pliki w oryginalnej jakości") {
                ForEach(draft.attachments) { attachment in
                    HStack {
                        Text(attachment.name).lineLimit(nil)
                        Spacer()
                        Button(role: .destructive) { draft.attachments.removeAll { $0.id == attachment.id } } label: { Image(systemName: "trash") }.buttonStyle(.borderless)
                    }
                }
                Button { importingFiles = true } label: { Label("Dodaj pliki", systemImage: "paperclip") }
                Text("Bez limitu liczby i rozmiaru w aplikacji. Wymagane wolne miejsce na urządzeniu.").font(BrandFont.footnote).foregroundStyle(.secondary)
            }
            errorSection
        }
    }

    private var editorTitle: String { store.record(draft.id) == nil ? draft.kind.rawValue : "Edytuj" }
    private var identityTitle: String { draft.workspace.rawValue + " · " + draft.kind.rawValue }
    private var namePlaceholder: String {
        switch draft.kind {
        case .folder: return "Nazwa folderu / budowy"
        case .estimate: return "Nazwa kosztorysu"
        default: return "Tytuł"
        }
    }
    private var deadlineTitle: String { draft.kind == .device ? "Następna kontrola" : "Termin / data wykonania" }
    private var isBusy: Bool { photoBusy || saveBusy }
    private var saveDisabled: Bool { draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isBusy }
    private var checkpointSummary: String { "\(draft.checkpoints.filter(\.done).count)/\(draft.checkpoints.count)" }
    private var availableDevices: [Record] {
        store.list(draft.workspace, .device).filter { draft.siteID == nil || $0.siteID == draft.siteID }
    }

    private var identitySection: some View {
        Section {
            TextField(namePlaceholder, text: $draft.title).accessibilityIdentifier("record-title")
            if draft.kind != .site && !draft.isHomeTask { sitePicker }
            if draft.kind != .folder && draft.kind != .site && !draft.isHomeTask { folderPicker }
            if !draft.isHomeTask { industryPicker }
            if draft.workspace == .work && (draft.isAction || draft.kind == .work) { devicePicker }
            if draft.kind == .site { TextField("Adres / lokalizacja", text: $draft.address) }
            if draft.kind == .device {
                TextField("Producent / model", text: $draft.model)
                HStack {
                    TextField("Numer seryjny", text: $draft.serial)
                    Button { scanning = true } label: { Image(systemName: "qrcode.viewfinder") }.buttonStyle(.borderless).accessibilityLabel("Skanuj kod QR lub kreskowy")
                }
            }
        } header: { Text(identityTitle) }
    }

    @ViewBuilder private var iconSection: some View {
        if draft.isAction || draft.kind == .work || draft.kind == .device || draft.kind == .estimate {
            Section("Ikona wpisu") {
                NavigationLink {
                    TaskIconPickerList(selection: $draft.iconID, workspace: draft.workspace,
                                       automaticTitle: draft.workspace == .home ? "Automatyczna" : "Automatyczna (według branży)",
                                       automaticSymbol: TaskIcons.symbol(id: nil, workspace: draft.workspace, kind: draft.kind, industry: draft.industry))
                } label: { Label(TaskIcons.options.first(where: { $0.id == draft.iconID })?.title ?? "Automatyczna", systemImage: draft.displayIcon) }
            }
        }
    }
    private var sitePicker: some View {
        Picker("Obiekt", selection: $draft.siteID) {
            Text("Bez obiektu").tag(nil as UUID?)
            ForEach(store.list(draft.workspace, .site)) { entry in Text(entry.title).tag(Optional(entry.id)) }
        }
    }
    private var devicePicker: some View {
        Picker("Urządzenie", selection: $draft.deviceID) {
            Text("Bez urządzenia").tag(nil as UUID?)
            ForEach(availableDevices) { entry in Text(entry.title).tag(Optional(entry.id)) }
        }
    }
    private var folderPicker: some View {
        Picker("Folder robót", selection: $draft.folderID) {
            Text("Bez folderu").tag(nil as UUID?)
            ForEach(store.list(draft.workspace, .folder)) { entry in Text(entry.title).tag(Optional(entry.id)) }
        }
    }
    private var industryPicker: some View {
        Picker("Branża", selection: $draft.industry) {
            ForEach(industries, id: \.self) { industry in
                Label(industry, systemImage: industrySymbol(industry)).tag(industry)
            }
        }
    }

    @ViewBuilder private var organizationSection: some View {
        if draft.isAction || draft.kind == .work {
            Section {
                if draft.workspace == .home && !draft.isHomeTask {
                    Picker("Wykonawca", selection: $draft.service) {
                        Text("Mogę wykonać sam").tag(false)
                        Text("Wymaga serwisanta").tag(true)
                    }
                }
                Picker("Pilność", selection: $draft.urgency) {
                    ForEach(["Krytyczna", "Wysoka", "Normalna", "Niska"], id: \.self) { Text($0) }
                }
            } header: { Text(draft.isHomeTask ? "Pilność" : "Organizacja pracy") }
        }
    }

    @ViewBuilder private var scheduleSection: some View {
        if draft.kind != .folder && draft.kind != .site {
            Section("Termin i przypomnienie") {
                Toggle("Ustaw termin", isOn: $draft.hasDate)
                if draft.hasDate {
                    DatePicker(deadlineTitle, selection: $draft.date, displayedComponents: [.date])
                    Toggle("Godzina terminu", isOn: $deadlineHasTime).accessibilityIdentifier("deadline-time-toggle")
                    if deadlineHasTime { DatePicker("Godzina", selection: $draft.date, displayedComponents: [.hourAndMinute]) }
                }
                if !draft.done && draft.kind != .work { reminderFields }
                if draft.kind == .inspection { recurrencePicker }
            }
        }
    }
    private var reminderFields: some View {
        Group {
            Toggle("Przypomnij na iPhonie", isOn: $draft.reminderEnabled)
            if draft.reminderEnabled {
                Picker("Rodzaj przypomnienia", selection: $reminderLead) {
                    Text("Przed terminem").tag(true)
                    Text("Dokładna godzina").tag(false)
                }.pickerStyle(.segmented).accessibilityIdentifier("reminder-mode")
                if reminderLead {
                    Stepper(value: $leadAmount, in: 1...999) {
                        Text("\(leadAmount) \(leadUnit == "h" ? "godz." : "min") przed terminem").font(BrandFont.body)
                    }
                    Picker("Jednostka", selection: $leadUnit) {
                        Text("Minuty").tag("min")
                        Text("Godziny").tag("h")
                    }.pickerStyle(.segmented)
                    if draft.hasDate && deadlineHasTime {
                        Text("Powiadomienie: " + draft.date.addingTimeInterval(-Double(ReminderLead.minutes(leadAmount, unit: leadUnit)) * 60).formatted(date: .abbreviated, time: .shortened))
                            .font(BrandFont.caption).foregroundStyle(.secondary)
                    } else {
                        Text("Ustaw termin z godziną, aby liczyć przypomnienie z wyprzedzeniem.").font(BrandFont.caption).foregroundStyle(.orange)
                    }
                } else {
                    DatePicker("Data i godzina alarmu", selection: $draft.reminderDate, displayedComponents: [.date, .hourAndMinute])
                }
                Text("Alarm zadziała także po zamknięciu aplikacji, jeśli zezwolisz na powiadomienia.")
                    .font(BrandFont.caption).foregroundStyle(.secondary)
            }
        }
    }
    private var recurrencePicker: some View {
        Picker("Powtarzaj przegląd", selection: $draft.repeatMonths) {
            Text("Jednorazowo").tag(0)
            Text("Co miesiąc").tag(1)
            Text("Co 3 miesiące").tag(3)
            Text("Co pół roku").tag(6)
            Text("Co rok").tag(12)
            Text("Co 5 lat").tag(60)
        }
    }

    @ViewBuilder private var taskChecklistSection: some View {
        if draft.kind == .task {
            Section {
                NavigationLink { TaskChecklistEditor(points: $draft.checkpoints) } label: {
                    HStack {
                        Label("Checklista zadania", systemImage: "checklist")
                        Spacer()
                        Text(checkpointSummary).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
    @ViewBuilder private var ipAddressSection: some View {
        if draft.workspace == .work && (draft.kind == .task || draft.kind == .site) {
            Section(draft.kind == .site ? "Plan adresacji IP obiektu" : "Sieć na budowie") {
                NavigationLink { IPAddressPlanEditor(devices: $ipDevices) } label: {
                    Label("Adresacja IP · urządzenia: \(IPAddressPlan.cleaned(ipDevices).count)", systemImage: "network")
                }
            }
        }
    }
    private var notesSection: some View {
        Section("Notatki") { TextField("Opis, zakres prac, objawy…", text: $draft.notes, axis: .vertical).lineLimit(4...12) }
    }
    private var importantSection: some View {
        Section("Ważne informacje") { TextField("Ustalenia z klientem, brakujące materiały…", text: $draft.important, axis: .vertical).lineLimit(3...10) }
    }

    @ViewBuilder private var inspectionSection: some View {
        if draft.kind == .inspection {
            Section("Checklista przeglądu") {
                ForEach($draft.checkpoints) { $point in InspectionPointEditor(point: $point) }
                    .onDelete { draft.checkpoints.remove(atOffsets: $0) }
                Button { draft.checkpoints.append(Checkpoint()) } label: { Label("Dodaj punkt", systemImage: "plus") }
                Button("Dodaj szablon oględzin", action: addInspectionTemplate)
            }
        }
    }
    @ViewBuilder private var estimateSection: some View {
        if draft.kind == .estimate {
            Section("Materiały i robocizna · ceny netto") {
                ForEach($draft.costs) { $line in EstimateLineEditor(line: $line) }
                    .onDelete { draft.costs.remove(atOffsets: $0) }
                Button { draft.costs.append(CostLine()) } label: { Label("Dodaj pozycję", systemImage: "plus.circle.fill") }
                    .buttonStyle(.borderless)
                Picker("VAT", selection: $draft.vat) { Text("0%").tag(0.0); Text("8%").tag(8.0); Text("23%").tag(23.0) }
                LabeledContent("Netto", value: currency(draft.net))
                LabeledContent("Brutto", value: currency(draft.gross)).font(BrandFont.headline)
            }
        }
    }

    private var photosSection: some View {
        Section {
            ForEach(draft.photoIDs, id: \.self) { name in photoRow(name) }
            if !photoBusy {
                galleryPicker
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Button { camera = true } label: { Label("Zrób zdjęcie", systemImage: "camera") }.disabled(photoBusy)
                }
            }
            if photoBusy { ProgressView("Zapisywanie zdjęć…") }
        } header: { Text("Zdjęcia (\(draft.photoIDs.count))") }
    }
    private var galleryPicker: some View {
        PhotosPicker(selection: $selectedPhotos, maxSelectionCount: nil, matching: .images) {
            Label("Wybierz z galerii", systemImage: "photo.on.rectangle")
        }.disabled(photoBusy)
    }
    private func photoRow(_ name: String) -> some View {
        HStack {
            if let image = UIImage(contentsOfFile: store.photoURL(name).path) {
                Image(uiImage: image).resizable().scaledToFill().frame(width: 70, height: 60).clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            }
            Text("Zdjęcie dokumentacyjne").font(BrandFont.caption)
            Spacer()
            Button(role: .destructive) { draft.photoIDs.removeAll { $0 == name } } label: { Image(systemName: "trash") }
        }
    }
    @ViewBuilder private var errorSection: some View {
        if let localError { Section { Text(localError).foregroundStyle(.red) } }
    }

    @ToolbarContentBuilder private var editorToolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .keyboard) { Spacer(); Button("Gotowe", action: dismissKeyboard) }
        ToolbarItem(placement: .cancellationAction) { Button("Anuluj") { dismiss() }.disabled(isBusy) }
        ToolbarItem(placement: .confirmationAction) { saveButton }
    }
    private var saveButton: some View {
        Button("Zapisz") { Task { await save() } }.bold().disabled(saveDisabled)
    }
    private func dismissKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
    private func reconcileSite(_ siteID: UUID?) {
        if let deviceID = draft.deviceID, let device = store.record(deviceID), device.siteID != siteID { draft.deviceID = nil }
        if let folderID = draft.folderID, let folder = store.record(folderID), folder.siteID != siteID { draft.folderID = nil }
    }
    private func selectDevice(_ deviceID: UUID?) {
        if let id = deviceID, let device = store.record(id) { draft.siteID = device.siteID; draft.industry = device.industry }
    }
    private func selectFolder(_ folderID: UUID?) {
        if let id = folderID, let folder = store.record(id) { draft.siteID = folder.siteID; draft.industry = folder.industry }
    }
    private func addCameraPhoto(_ image: UIImage) {
        guard let data = image.jpegData(compressionQuality: 0.95) else { localError = "Nie udało się odczytać zdjęcia."; return }
        do { draft.photoIDs.append(try store.addPhoto(data)) } catch { localError = error.localizedDescription }
    }
    private func addInspectionTemplate() {
        draft.checkpoints += [Checkpoint(title: "Zebrać zgłoszenia i dokumentację"), Checkpoint(title: "Sprawdzić widoczne komunikaty"), Checkpoint(title: "Wykonać diagnostykę w wymaganym zakresie", service: true), Checkpoint(title: "Zapisać wyniki i zalecenia", service: true)]
    }
    private func save() async {
        guard !saveBusy else { return }; saveBusy = true; defer { saveBusy = false }
        if draft.kind == .inspection && draft.repeatMonths > 0 && !draft.hasDate { localError = "Przegląd cykliczny wymaga daty."; return }
        if draft.checkpoints.contains(where: { $0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) { localError = "Uzupełnij treść wszystkich punktów checklisty."; return }
        guard draft.costs.allSatisfy({ $0.quantity.isFinite && $0.price.isFinite && $0.quantity >= 0 && $0.price >= 0 }) else { localError = "Podaj poprawną ilość i cenę w każdej pozycji, np. 2,5 lub 12,99."; return }
        if draft.costs.contains(where: { $0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) { localError = "Uzupełnij nazwy pozycji kosztorysu."; return }
        do { try ReminderLead.apply(to: &draft, hasTime: deadlineHasTime, lead: draft.reminderEnabled && reminderLead ? ReminderLead(amount: leadAmount, unit: leadUnit) : nil) }
        catch { localError = error.localizedDescription; return }
        if draft.reminderEnabled && !draft.done && draft.reminderDate <= Date() && (store.record(draft.id)?.reminderDate != draft.reminderDate || store.record(draft.id)?.reminderEnabled != true) { localError = "Wybierz przyszłą datę i godzinę przypomnienia."; return }
        if draft.kind == .work { draft.done = true }
        let addresses = IPAddressPlan.cleaned(ipDevices)
        if addresses.contains(where: { $0.name.isEmpty || $0.address.isEmpty }) { localError = "W adresacji IP uzupełnij nazwę i adres każdego urządzenia lub usuń pustą pozycję."; return }
        var saved = draft
        saved.notes = IPAddressPlan.compose(body: draft.notes, devices: addresses)
        if store.saveEdited(saved, original: original) {
            if draft.reminderEnabled && !draft.done { await store.requestNotifications() }
            dismiss()
        } else { localError = store.error ?? "Nie udało się zapisać wpisu." }
    }
    private func loadPhotos(_ items: [PhotosPickerItem]) async {
        guard !items.isEmpty else { return }; photoBusy = true; defer { photoBusy = false; selectedPhotos = [] }
        for item in items {
            do {
                guard let data = try await item.loadTransferable(type: Data.self) else { throw CocoaError(.fileReadCorruptFile) }
                draft.photoIDs.append(try autoreleasepool { try store.addPhoto(data) })
                await Task.yield()
            } catch { localError = "Nie dodano zdjęcia: \(error.localizedDescription)" }
        }
    }
}
struct CameraPicker: UIViewControllerRepresentable {
    @Environment(\.dismiss) var dismiss
    let onImage: (UIImage) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIViewController(context: Context) -> UIImagePickerController { let picker = UIImagePickerController(); picker.sourceType = .camera; picker.delegate = context.coordinator; return picker }
    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}
    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ parent: CameraPicker) { self.parent = parent }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) { if let image = info[.originalImage] as? UIImage { parent.onImage(image) }; parent.dismiss() }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { parent.dismiss() }
    }
}

private struct EstimateLineEditor: View {
    @Binding var line: CostLine
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("Nazwa pozycji", text: $line.title)
            Toggle("Robocizna", isOn: $line.labor)
            EstimateNumberField(title: "Ilość", value: $line.quantity)
            TextField("Jednostka, np. szt., m, godz.", text: $line.unit)
            EstimateNumberField(title: "Cena netto", value: $line.price)
            Text(currency(line.total)).font(BrandFont.headline)
        }.padding(.vertical, 5)
    }
}

private struct InspectionPointEditor: View {
    @Binding var point: Checkpoint
    var body: some View {
        VStack(alignment: .leading) {
            TextField("Czynność", text: $point.title)
            Toggle("Wymaga serwisanta", isOn: $point.service)
        }
    }
}
