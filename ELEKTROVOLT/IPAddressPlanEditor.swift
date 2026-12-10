import SwiftUI
import UniformTypeIdentifiers

struct IPAddressPlanEditor: View {
    @Binding var devices: [IPDevice]
    var hint = "Zestawienie dotyczy tego zadania i przypisanego obiektu. Zapiszesz je przyciskiem Zapisz w formularzu zadania."
    @State private var importing = false
    @State private var pending: [IPDevice] = []
    @State private var askMode = false
    @State private var message: String?
    @State private var exported: SharedFile?
    private var problems: [IPAddressPlan.Problem] { IPAddressPlan.problems(devices) }
    private var duplicated: Set<String> { Set(IPAddressPlan.duplicates(devices).keys) }
    var body: some View {
        List {
            Section {
                Text(hint).font(BrandFont.footnote).foregroundStyle(.secondary)
                Button { importing = true } label: { Label("Wczytaj z Excela (.xlsx, .xls) lub CSV", systemImage: "tablecells.badge.ellipsis") }
                if !IPAddressPlan.cleaned(devices).isEmpty {
                    Button { exportCSV() } label: { Label("Eksportuj do pliku (CSV dla Excela)", systemImage: "square.and.arrow.up") }
                }
            }
            if !problems.isEmpty {
                Section("Do sprawdzenia · \(problems.count)") {
                    ForEach(problems, id: \.id) { p in
                        Label("Wiersz \(p.row + 1): \(p.text)", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red).font(BrandFont.footnote)
                    }
                }
            }
            ForEach($devices) { $device in
                Section {
                    IPDeviceFields(device: $device, duplicate: duplicated.contains(device.address.trimmingCharacters(in: .whitespaces)))
                    Button("Usuń urządzenie", role: .destructive) { devices.removeAll { $0.id == device.id } }
                } header: { Text("\((devices.firstIndex { $0.id == device.id } ?? 0) + 1). \(device.name.isEmpty ? "Urządzenie" : device.name)") }
            }
            Button { devices.append(IPDevice()) } label: { Label("Dodaj urządzenie", systemImage: "plus.circle.fill") }
        }
        .navigationTitle("Adresacja IP").navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $importing, allowedContentTypes: [.spreadsheet, .commaSeparatedText, .plainText, .data]) { result in load(result) }
        .confirmationDialog("Wczytano urządzenia: \(pending.count)", isPresented: $askMode, titleVisibility: .visible) {
            Button("Dopisz do listy") { devices = IPAddressPlan.cleaned(devices) + pending; pending = [] }
            Button("Zastąp listę", role: .destructive) { devices = pending; pending = [] }
            Button("Anuluj", role: .cancel) { pending = [] }
        }
        .alert("Adresacja IP", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) { Button("OK") {} } message: { Text(message ?? "") }
        .sheet(item: $exported) { ShareSheet(items: [$0.url]) }
    }
    private func load(_ result: Result<URL, Error>) {
        do {
            let url = try result.get()
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            let data = try Data(contentsOf: url)
            let ext = url.pathExtension.lowercased()
            let rows: [[String]]
            if ext == "csv" || ext == "txt" { rows = IPAddressPlan.csvRows(String(decoding: data, as: UTF8.self)) }
            else { rows = try ExcelReader.firstSheet(data) }
            let found = try IPAddressPlan.fromRows(rows)
            guard !found.isEmpty else { message = "W pliku nie ma wierszy z urządzeniami."; return }
            pending = found
            if IPAddressPlan.cleaned(devices).isEmpty { devices = found; pending = []; message = "Wczytano urządzenia: \(found.count)." } else { askMode = true }
        } catch { message = error.localizedDescription }
    }
    private func exportCSV() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Adresacja IP.csv")
        do {
            try (Data([0xEF, 0xBB, 0xBF]) + Data(IPAddressPlan.csv(devices).utf8)).write(to: url, options: .atomic)
            exported = SharedFile(url: url)
        } catch { message = error.localizedDescription }
    }
}
private struct IPDeviceFields: View {
    @Binding var device: IPDevice
    var duplicate = false
    var body: some View {
        Group {
            TextField("Nazwa, np. Kamera 01 / rejestrator", text: $device.name)
            TextField("Adres IP, np. 192.168.1.10", text: $device.address).textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.numbersAndPunctuation)
                .foregroundStyle(duplicate ? Color.red : Color.primary)
                .overlay(alignment: .trailing) { if duplicate { Text("Powtórzony").font(BrandFont.caption).foregroundStyle(.red) } }
            TextField("Maska/prefiks, np. 255.255.255.0 lub /24", text: $device.mask).textInputAutocapitalization(.never).autocorrectionDisabled()
            TextField("Brama, np. 192.168.1.1", text: $device.gateway).textInputAutocapitalization(.never).autocorrectionDisabled()
            TextField("Opis · opcjonalnie", text: $device.note)
        }
    }
}

struct IPAddressPlanSection: View {
    let entry: Record
    let site: String?
    let share: (String) -> Void
    private var devices: [IPDevice] { IPAddressPlan.split(entry.notes).devices }
    var body: some View {
        Section("Adresacja IP") {
            ForEach(devices) { device in
                VStack(alignment: .leading, spacing: 5) {
                    Text(device.name).font(BrandFont.headline)
                    LabeledContent("IP", value: device.address)
                    if !device.mask.isEmpty { LabeledContent("Maska/prefiks", value: device.mask) }
                    if !device.gateway.isEmpty { LabeledContent("Brama", value: device.gateway) }
                    if !device.note.isEmpty { Text(device.note).font(BrandFont.caption).foregroundStyle(.secondary) }
                }.textSelection(.enabled)
            }
            Button { share(IPAddressPlan.share(title: entry.title, site: site, devices: devices)) } label: {
                Label("Udostępnij adresację IP", systemImage: "square.and.arrow.up")
            }
        }
    }
}
