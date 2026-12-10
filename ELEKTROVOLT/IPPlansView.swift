import SwiftUI

/// Urządzenia → Adresacja IP: plany adresów obiektów (zapis w notatkach obiektu, format wspólny z Windows)
/// powiązane z rejestrem urządzeń obiektu.
enum DeviceIP {
    static func key(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
    /// Wiersz planu adresacji obiektu, którego nazwa odpowiada urządzeniu z rejestru.
    static func entry(for device: Record, in records: [Record]) -> IPDevice? {
        guard device.kind == .device, let siteID = device.siteID,
              let site = records.first(where: { $0.id == siteID }) else { return nil }
        return IPAddressPlan.split(site.notes).devices.first { key($0.name) == key(device.title) && !key(device.title).isEmpty }
    }
}

struct IPPlansView: View {
    @EnvironmentObject private var store: Store
    var body: some View {
        let sites = store.list(.work, .site).sorted { $0.title.localizedCompare($1.title) == .orderedAscending }
        List {
            if sites.isEmpty {
                EmptyViewCard(title: "Najpierw dodaj obiekt", text: "Plan adresacji należy do obiektu. Dodaj obiekt, a potem wpisz lub wczytaj z Excela adresy kamer i rejestratorów.")
            }
            ForEach(sites) { site in
                let count = IPAddressPlan.split(site.notes).devices.count
                NavigationLink { SiteIPPlanView(siteID: site.id) } label: {
                    HStack {
                        Label(site.title, systemImage: "building.2")
                        Spacer()
                        Text(count == 0 ? "brak" : "\(count)").font(BrandFont.caption).foregroundStyle(.secondary)
                    }
                }.accessibilityIdentifier("ip-site-\(site.title)")
            }
        }
        .scrollContentBackground(.hidden).background(EVBackground(workspace: .work))
        .navigationTitle("Adresacja IP")
    }
}

struct SiteIPPlanView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    let siteID: UUID
    @State private var devices: [IPDevice] = []
    @State private var loaded = false
    @State private var message: String?
    private var site: Record? { store.record(siteID) }
    private var registered: [Record] { store.list(.work, .device).filter { $0.siteID == siteID } }
    private var missing: [IPDevice] {
        let names = Set(registered.map { DeviceIP.key($0.title) })
        return IPAddressPlan.cleaned(devices).filter { !DeviceIP.key($0.name).isEmpty && !names.contains(DeviceIP.key($0.name)) }
    }
    var body: some View {
        IPAddressPlanEditor(devices: $devices, hint: "Plan adresacji obiektu „\(site?.title ?? "")”. Zmiany zapisują się po dotknięciu Zapisz.")
            .safeAreaInset(edge: .bottom) {
                if !missing.isEmpty || !registered.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        if !missing.isEmpty {
                            Button { register() } label: { Label("Dodaj do rejestru urządzeń: \(missing.count)", systemImage: "plus.circle.fill") }
                                .buttonStyle(.borderedProminent).accessibilityIdentifier("ip-register")
                        }
                        if !registered.isEmpty {
                            NavigationLink { DetailView(id: siteID) } label: { Label("Obiekt, urządzenia i zadania", systemImage: "building.2") }
                        }
                        if let message { Text(message).font(BrandFont.caption).foregroundStyle(.secondary) }
                    }
                    .padding(12).frame(maxWidth: .infinity, alignment: .leading).background(.ultraThinMaterial)
                }
            }
            .navigationTitle(site?.title ?? "Adresacja IP")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Zapisz") { save() }.accessibilityIdentifier("ip-save") } }
            .onAppear {
                guard !loaded, let site else { return }
                devices = IPAddressPlan.split(site.notes).devices; loaded = true
            }
    }
    @discardableResult private func save() -> Bool {
        guard let original = site else { return false }
        var updated = original
        updated.notes = IPAddressPlan.compose(body: IPAddressPlan.split(original.notes).body, devices: IPAddressPlan.cleaned(devices))
        guard updated.notes != original.notes else { message = "Brak zmian do zapisania."; return true }
        let ok = store.saveEdited(updated, original: original)
        message = ok ? "Zapisano plan adresacji." : (store.error ?? "Nie udało się zapisać.")
        return ok
    }
    private func register() {
        guard save() else { return }
        var added = 0
        for item in missing {
            var device = Record(); device.workspace = .work; device.kind = .device
            device.title = item.name; device.siteID = siteID
            device.notes = ["IP: " + item.address, item.mask.isEmpty ? "" : "Maska: " + item.mask, item.gateway.isEmpty ? "" : "Brama: " + item.gateway, item.note].filter { !$0.isEmpty }.joined(separator: "\n")
            if store.save(device) { added += 1 }
        }
        message = "Dodano do rejestru: \(added)."
    }
}
