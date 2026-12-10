import Foundation

/// Lokalizacja obiektu: ev.geo {lat, lon, q: adres} — ten sam zapis co Windows (geokodowanie OSM).
/// Współrzędne są ważne tylko dla adresu, z którego powstały (po zmianie adresu liczone są od nowa).
enum SiteMap {
    static func double(_ v: EVJSONValue?) -> Double? {
        switch v { case .number(let d)?: return d; case .integer(let i)?: return Double(i); case .string(let s)?: return Double(s); default: return nil }
    }
    static func coordinate(_ r: Record) -> (lat: Double, lon: Double)? {
        guard case let .object(geo)? = r.evFields["geo"], let lat = double(geo["lat"]), let lon = double(geo["lon"]),
              (-90...90).contains(lat), (-180...180).contains(lon) else { return nil }
        let q = geo["q"]?.stringValue ?? ""
        guard q.isEmpty || q.trimmingCharacters(in: .whitespaces) == r.address.trimmingCharacters(in: .whitespaces) else { return nil }
        return (lat, lon)
    }
    static func withCoordinate(_ r: Record, lat: Double, lon: Double) -> Record {
        var next = r; var f = next.evFields
        f["geo"] = .object(["lat": .number(lat), "lon": .number(lon), "q": .string(r.address.trimmingCharacters(in: .whitespaces))])
        next.evFields = f
        return next
    }
    /// Nawigacja jednym kliknięciem: Apple Mapy (iPhone) lub Google Maps.
    static func navigationURL(_ r: Record, google: Bool = false) -> URL? {
        let destination: String
        if let c = coordinate(r) { destination = String(format: "%.6f,%.6f", c.lat, c.lon) }
        else if !r.address.trimmingCharacters(in: .whitespaces).isEmpty { destination = r.address.trimmingCharacters(in: .whitespaces) }
        else { return nil }
        var components = URLComponents(string: google ? "https://www.google.com/maps/dir/" : "https://maps.apple.com/")!
        components.queryItems = google ? [URLQueryItem(name: "api", value: "1"), URLQueryItem(name: "destination", value: destination)] : [URLQueryItem(name: "daddr", value: destination), URLQueryItem(name: "dirflg", value: "d")]
        return components.url
    }
}
