import SwiftUI
import MapKit
import CoreLocation

/// Mapa obiektów (Praca) z nawigacją jednym kliknięciem do klienta.
struct SitesMapView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.openURL) private var openURL
    let focus: UUID?
    @State private var position: MapCameraPosition = .automatic
    @State private var selected: UUID?
    @State private var locating = false
    @State private var status: String?
    @State private var detail: SiteTarget?
    struct SiteTarget: Identifiable, Hashable { let id: UUID }
    private var sites: [Record] { store.records.filter { $0.workspace == .work && $0.kind == .site }.sorted { $0.title.localizedCompare($1.title) == .orderedAscending } }
    var body: some View {
        let placed = sites.compactMap { s in SiteMap.coordinate(s).map { SitePin(id: s.id, title: s.title, coordinate: CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon)) } }
        let missing = sites.filter { SiteMap.coordinate($0) == nil && !$0.address.trimmingCharacters(in: .whitespaces).isEmpty }
        VStack(spacing: 0) {
            Map(position: $position, selection: $selected) {
                ForEach(placed) { pin in
                    Marker(pin.title, systemImage: "building.2.fill", coordinate: pin.coordinate).tint(Workspace.work.color).tag(pin.id)
                }
            }
            .mapControls { MapCompass(); MapScaleView() }
            .frame(minHeight: 300)
            List {
                if let id = selected, let site = store.record(id) {
                    Section("Wybrany obiekt") { siteRow(site, highlighted: true) }
                }
                if !missing.isEmpty {
                    Section {
                        Button { Task { await locate(missing) } } label: { Label(locating ? "Szukam adresów…" : "Znajdź na mapie obiekty z adresem (\(missing.count))", systemImage: "mappin.and.ellipse") }.disabled(locating)
                        if let status { Text(status).font(BrandFont.footnote).foregroundStyle(.secondary) }
                    }
                }
                Section("Obiekty · \(sites.count)") {
                    if sites.isEmpty { EmptyViewCard(title: "Brak obiektów", text: "Dodaj obiekt z adresem, aby zobaczyć go na mapie.") }
                    ForEach(sites) { site in siteRow(site, highlighted: false) }
                }
            }
            .scrollContentBackground(.hidden).background(EVBackground(workspace: .work))
        }
        .navigationTitle("Mapa obiektów").navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $detail) { DetailView(id: $0.id) }
        .onAppear {
            if let focus, let c = store.record(focus).flatMap(SiteMap.coordinate) {
                selected = focus
                position = .region(MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: c.lat, longitude: c.lon), span: MKCoordinateSpan(latitudeDelta: 0.02, longitudeDelta: 0.02)))
            }
            if !missing.isEmpty && !locating { Task { await locate(missing) } }
        }
    }
    private func siteRow(_ site: Record, highlighted: Bool) -> some View {
        HStack(spacing: 10) {
            Button {
                if let c = SiteMap.coordinate(site) {
                    selected = site.id
                    withAnimation { position = .region(MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: c.lat, longitude: c.lon), span: MKCoordinateSpan(latitudeDelta: 0.02, longitudeDelta: 0.02))) }
                }
            } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text(site.title).font(BrandFont.headline).foregroundStyle(.primary)
                    Text(site.address.isEmpty ? "Brak adresu — uzupełnij w edycji obiektu" : site.address).font(BrandFont.caption).foregroundStyle(.secondary)
                }
            }.buttonStyle(.borderless)
            Spacer()
            if let url = SiteMap.navigationURL(site) {
                Menu {
                    Button { openURL(url) } label: { Label("Apple Mapy", systemImage: "map") }
                    if let google = SiteMap.navigationURL(site, google: true) { Button { openURL(google) } label: { Label("Google Maps", systemImage: "globe") } }
                } label: {
                    Label("Nawiguj", systemImage: "location.fill").font(BrandFont.subheadline.bold()).padding(.horizontal, 12).padding(.vertical, 8)
                        .background(Capsule().fill(Workspace.work.color)).foregroundStyle(.black)
                } primaryAction: { openURL(url) }
            }
            Button { detail = SiteTarget(id: site.id) } label: { Image(systemName: "info.circle").font(.title3) }.buttonStyle(.borderless).accessibilityLabel("Karta obiektu")
        }
        .listRowBackground(highlighted ? AnyView(Workspace.work.color.opacity(0.18)) : AnyView(GlassRowBackground()))
    }
    /// Geokodowanie adresów (Apple), po jednym — wynik zapisany w ev.geo, więc Windows też go użyje.
    private func locate(_ list: [Record]) async {
        locating = true; defer { locating = false }
        var found = 0
        for site in list.prefix(40) {
            guard let placemark = try? await CLGeocoder().geocodeAddressString(site.address, in: nil, preferredLocale: Locale(identifier: "pl_PL")).first,
                  let location = placemark.location, let current = store.record(site.id) else { continue }
            if store.saveEdited(SiteMap.withCoordinate(current, lat: location.coordinate.latitude, lon: location.coordinate.longitude), original: current) { found += 1 }
            try? await Task.sleep(nanoseconds: 300_000_000)
        }
        status = found == list.count ? "Wszystkie obiekty są na mapie." : "Znaleziono \(found) z \(list.count). Sprawdź pozostałe adresy."
        position = .automatic
    }
}

private struct SitePin: Identifiable { let id: UUID; let title: String; let coordinate: CLLocationCoordinate2D }
