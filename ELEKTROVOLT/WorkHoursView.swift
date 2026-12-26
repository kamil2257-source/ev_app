import SwiftUI
import PhotosUI

struct WorkHoursView: View {
    @EnvironmentObject private var store: Store
    @State private var year = Calendar.current.component(.year, from: Date())
    @State private var month = Calendar.current.component(.month, from: Date())
    @State private var editing: Record?
    @State private var share: SharedFile?
    @State private var monthNote = ""
    @FocusState private var noteFocused: Bool
    @State private var pickedPhotos: [PhotosPickerItem] = []
    @State private var photoError: String?
    private var monthPhotos: [String] { store.record(WorkMonthNote.id(year: year, month: month))?.photoIDs ?? [] }
    private let months = ["Styczeń", "Luty", "Marzec", "Kwiecień", "Maj", "Czerwiec", "Lipiec", "Sierpień", "Wrzesień", "Październik", "Listopad", "Grudzień"]
    private var days: [String] { (1...max(1, WorkHours.count(year: year, month: month))).map { WorkHours.key(year: year, month: month, day: $0) } }
    private var total: Int { days.reduce(0) { $0 + (WorkHours.records(store.records, day: $1).first?.workHours?.minutes ?? 0) } }
    var body: some View {
        List {
            Section {
                HStack {
                    Picker("Miesiąc", selection: $month) { ForEach(1...12, id: \.self) { Text(months[$0 - 1]).tag($0) } }
                    Picker("Rok", selection: $year) { ForEach(1900...2100, id: \.self) { Text(String($0)).tag($0) } }
                }
                HStack {
                    Button { export() } label: { Label("PDF", systemImage: "doc.text") }.accessibilityIdentifier("hours-pdf")
                    Spacer()
                    Button { export() } label: { Label("Udostępnij", systemImage: "square.and.arrow.up") }
                }.buttonStyle(.borderless)
            }
            Section {
                HStack { Text("Dzień").frame(width: 42); Text(months[month - 1] + " " + String(year)).frame(maxWidth: .infinity); Text("Godz.").frame(width: 64) }.font(BrandFont.subheadline.bold())
                    .listRowBackground(Workspace.work.color).foregroundStyle(.black)
                ForEach(days, id: \.self) { day in dayRow(day) }
                HStack { Text("Suma godzin").bold(); Spacer(); Text(WorkHours.format(total)).bold().monospacedDigit() }
                    .listRowBackground(Workspace.work.color.opacity(0.18))
            } footer: { Text("U = urlop · L4 = chorobowe. Dotknij dnia, aby go edytować. Suma obejmuje wpisane godziny do rozliczenia, w tym urlop.") }
            Section {
                TextField("Ogólne notatki do miesiąca: ustalenia, nadgodziny, delegacje, rozliczenia…", text: $monthNote, axis: .vertical)
                    .lineLimit(4...14).focused($noteFocused).accessibilityIdentifier("hours-month-note")
                Button { saveMonthNote(announce: true) } label: { Label("Zapisz notatkę", systemImage: "checkmark.circle") }
                    .disabled(monthNote.trimmingCharacters(in: .whitespacesAndNewlines) == WorkMonthNote.text(store.records, year: year, month: month).trimmingCharacters(in: .whitespacesAndNewlines))
            } header: { Text("Notatki do miesiąca") } footer: { Text("Notatka trafia na koniec PDF z godzinami i synchronizuje się z wersją Windows.") }
            Section {
                if !monthPhotos.isEmpty {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 8)], spacing: 8) {
                        ForEach(monthPhotos, id: \.self) { name in
                            ZStack(alignment: .topTrailing) {
                                Color.clear.aspectRatio(4/3, contentMode: .fit)
                                    .overlay { if let image = UIImage(contentsOfFile: store.photoURL(name).path) { Image(uiImage: image).resizable().scaledToFill() } }
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                                Button(role: .destructive) { removePhoto(name) } label: {
                                    Image(systemName: "trash").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white).padding(7).background(Circle().fill(.black.opacity(0.6)))
                                }.buttonStyle(.plain).padding(4).accessibilityLabel("Usuń zdjęcie")
                            }
                        }
                    }.padding(.vertical, 4)
                }
                PhotosPicker(selection: $pickedPhotos, maxSelectionCount: nil, matching: .images) {
                    Label("Dodaj zdjęcia", systemImage: "photo.badge.plus")
                }.accessibilityIdentifier("hours-photo-add")
                if let photoError { Text(photoError).font(BrandFont.caption).foregroundStyle(.red) }
            } header: { Text("Zdjęcia do miesiąca" + (monthPhotos.isEmpty ? "" : " · \(monthPhotos.count)")) } footer: { Text("Zdjęcia trafiają do PDF z godzinami, po 6 na stronie, i synchronizują się z wersją Windows.") }
            let conflicts = days.flatMap { Array(WorkHours.records(store.records, day: $0).dropFirst()) }
            if !conflicts.isEmpty { Section("Sprzeczne wpisy — sprawdź kopie") {
                Text("Ten sam dzień zmieniono na obu urządzeniach. Zachowano kopię. Sprawdź wpisy, usuń niepotrzebne kopie, a następnie wyeksportuj PDF.").font(BrandFont.footnote)
                ForEach(conflicts) { record in
                    HStack { Button(record.title) { editing = record }; Spacer(); Button(role: .destructive) { store.delete(record) } label: { Image(systemName: "trash") } }.buttonStyle(.borderless)
                }
            } }
        }.navigationTitle("Godziny pracy").navigationBarTitleDisplayMode(.inline).tint(Workspace.work.readableAccent)
            .sheet(item: $editing) { WorkHoursEditor(initial: $0) }
            .sheet(item: $share) { ShareSheet(items: [$0.url]) }
            .onAppear { loadMonthNote() }
            .onChange(of: month) { _, _ in loadMonthNote() }
            .onChange(of: year) { _, _ in loadMonthNote() }
            .onChange(of: noteFocused) { _, focused in if !focused { saveMonthNote(announce: false) } }
            .onChange(of: pickedPhotos) { _, items in
                guard !items.isEmpty else { return }
                Task { await addPhotos(items); pickedPhotos = [] }
            }
    }
    /// Zapisuje zdjęcia w rekordzie notatki miesiąca (tworzy go, jeśli nie ma jeszcze tekstu).
    private func updateMonthPhotos(_ change: ([String]) -> [String]) {
        let existing = store.record(WorkMonthNote.id(year: year, month: month))
        var updated = WorkMonthNote.record(existing: existing, year: year, month: month, monthName: months[month - 1], text: monthNote.trimmingCharacters(in: .whitespacesAndNewlines))
        updated.photoIDs = change(existing?.photoIDs ?? [])
        if let existing { _ = store.saveEdited(updated, original: existing) } else { _ = store.save(updated) }
    }
    private func addPhotos(_ items: [PhotosPickerItem]) async {
        var names: [String] = []
        for item in items {
            do {
                guard let data = try await item.loadTransferable(type: Data.self) else { continue }
                names.append(try autoreleasepool { try store.addPhoto(data) })
            } catch { photoError = "Nie udało się dodać zdjęcia: " + error.localizedDescription }
        }
        if !names.isEmpty { photoError = nil; updateMonthPhotos { $0 + names } }
    }
    private func removePhoto(_ name: String) { updateMonthPhotos { $0.filter { $0 != name } } }
    private func loadMonthNote() { monthNote = WorkMonthNote.text(store.records, year: year, month: month) }
    private func saveMonthNote(announce: Bool) {
        let text = monthNote.trimmingCharacters(in: .whitespacesAndNewlines)
        let existing = store.record(WorkMonthNote.id(year: year, month: month))
        guard text != (existing?.notes ?? "").trimmingCharacters(in: .whitespacesAndNewlines) else { return }
        if text.isEmpty, let existing, existing.photoIDs.isEmpty { store.delete(existing); return }
        let updated = WorkMonthNote.record(existing: existing, year: year, month: month, monthName: months[month - 1], text: text)
        if let existing { _ = store.saveEdited(updated, original: existing) } else { _ = store.save(updated) }
        if announce { noteFocused = false }
    }
    private func dayRow(_ day: String) -> some View {
        let entry = WorkHours.records(store.records, day: day).first
        let weekday = WorkHours.date(day).map { WorkHours.calendar.component(.weekday, from: $0) } ?? 0
        let weekend = weekday == 1 || weekday == 7
        let text = entry?.workHours?.label ?? (weekday == 1 ? "Niedziela" : weekday == 7 ? "Sobota" : "—")
        return Button {
            editing = entry ?? WorkHours(day: day).record()
        } label: {
            HStack {
                Text(String(Int(day.suffix(2)) ?? 0)).frame(width: 42)
                VStack(spacing: 3) {
                    Text(text)
                    if let note = entry?.workHours?.note, !note.isEmpty { Text(note).font(BrandFont.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
                }.frame(maxWidth: .infinity)
                Text(entry?.workHours.map { WorkHours.format($0.minutes) } ?? "").frame(width: 64)
            }.font(BrandFont.subheadline).monospacedDigit().foregroundStyle(weekend ? Workspace.work.readableAccent : Color.primary).frame(minHeight: 34)
        }.accessibilityIdentifier("hours-day-" + day)
            .listRowBackground(weekend ? Workspace.work.color.opacity(0.08) : Color(uiColor: .secondarySystemGroupedBackground))
    }
    private func export() {
        saveMonthNote(announce: false)
        guard !days.contains(where: { WorkHours.records(store.records, day: $0).count > 1 }) else { store.error = "Najpierw rozstrzygnij sprzeczne wpisy godzin."; return }
        do { share = SharedFile(url: try WorkHoursPDF.make(records: store.records, year: year, month: month, photoURLs: monthPhotos.map { store.photoURL($0) })) }
        catch { store.error = error.localizedDescription }
    }
}

struct WorkHoursEditor: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    let initial: Record
    @State private var hours: WorkHours
    @State private var amount: String
    @State private var dayNote: String
    @State private var message: String?
    @State private var clearConfirmation = false
    init(initial: Record) {
        self.initial = initial
        let h = initial.workHours ?? WorkHours(day: "2026-01-01")
        _hours = State(initialValue: h); _amount = State(initialValue: WorkHours.format(h.minutes)); _dayNote = State(initialValue: h.note ?? "")
    }
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Rodzaj dnia", selection: $hours.kind) { ForEach(WorkHours.kinds, id: \.self) { Text(WorkHours.labels[$0] ?? $0).tag($0) } }
                    if hours.kind == "work" {
                        TextField("Od, np. 07:00", text: $hours.start).keyboardType(.numbersAndPunctuation)
                        TextField("Do, np. 16:00", text: $hours.end).keyboardType(.numbersAndPunctuation)
                    }
                    TextField("Godziny do rozliczenia", text: $amount).keyboardType(.decimalPad).accessibilityIdentifier("hours-amount")
                } header: {
                    Text(hours.day.split(separator: "-").reversed().joined(separator: "."))
                } footer: { Text("Czas od–do wylicza liczbę godzin. Możesz poprawić ją, np. po odjęciu przerwy. Zakończenie wcześniejsze niż rozpoczęcie oznacza pracę przez północ.") }
                Section("Notatka do dnia · widoczna w PDF") { TextField("Np. montaż kamer, dojazd, ustalenia…", text: $dayNote, axis: .vertical).lineLimit(3...10).accessibilityIdentifier("hours-note") }
                if let message { Section { Text(message).foregroundStyle(.red) } }
                if store.record(initial.id) != nil { Section { Button("Wyczyść dzień", role: .destructive) { clearConfirmation = true } } }
            }.navigationTitle("Godziny pracy").navigationBarTitleDisplayMode(.inline)
                .onChange(of: hours.kind) { _, kind in
                    if kind != "work" { hours.start = ""; hours.end = ""; amount = kind == "leave" ? "8" : "0" }
                    else { hours.start = "07:00"; hours.end = "16:00"; amount = "9" }
                }
                .onChange(of: hours.start) { _, _ in calculate() }.onChange(of: hours.end) { _, _ in calculate() }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Anuluj") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) { Button("Zapisz") { save() }.bold() }
                    ToolbarItemGroup(placement: .keyboard) { Spacer(); Button("Gotowe") { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) } }
                }
                .confirmationDialog("Wyczyścić ten wpis godzin?", isPresented: $clearConfirmation) {
                    Button("Wyczyść dzień", role: .destructive) { store.delete(initial); if store.record(initial.id) == nil { dismiss() } }
                }
        }.tint(Workspace.work.readableAccent)
    }
    private func calculate() { if hours.kind == "work", let value = WorkHours.duration(hours.start, hours.end) { amount = WorkHours.format(value) } }
    private func save() {
        guard let value = EstimateDecimal.parse(amount), value <= 24 else { message = "Podaj od 0 do 24 godzin, np. 7,5."; return }
        hours.minutes = Int((value * 60).rounded())
        let trimmedNote = dayNote.trimmingCharacters(in: .whitespacesAndNewlines)
        hours.note = trimmedNote.isEmpty ? nil : trimmedNote
        guard hours.valid else { message = "Sprawdź godziny od–do (format 07:00)."; return }
        let current = store.record(initial.id)
        // New entries use a deterministic ID. A concurrently created day is
        // reconciled by the existing three-way merge and conflict-copy path.
        var base = initial
        if current == nil { base.title = "" }
        if store.saveEdited(hours.record(existing: initial), original: base) { dismiss() }
        else { message = store.error ?? "Nie zapisano godzin." }
    }
}
