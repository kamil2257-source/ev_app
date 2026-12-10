import Foundation

struct IPDevice: Identifiable, Equatable {
    var id = UUID()
    var name = ""
    var address = ""
    var mask = ""
    var gateway = ""
    var note = ""
    var isEmpty: Bool { [name, address, mask, gateway, note].allSatisfy { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } }
}

// Readable note blocks keep existing Windows versions, backups and PDF export
// compatible without adding fields that an older client might discard.
enum IPAddressPlan {
    private static let begin = "--- Adresacja IP ---\n"
    private static let end = "\n--- Koniec adresacji IP ---"
    private static let labels = ["Urządzenie: ", "IP: ", "Maska/prefiks: ", "Brama: ", "Opis: "]
    static func split(_ notes: String) -> (body: String, devices: [IPDevice]) {
        guard let start = notes.range(of: begin), let stop = notes.range(of: end, range: start.upperBound..<notes.endIndex) else { return (notes, []) }
        let content = String(notes[start.upperBound..<stop.lowerBound])
        var devices: [IPDevice] = []
        for block in content.components(separatedBy: "\n\n") {
            let lines = block.components(separatedBy: "\n")
            guard lines.count == labels.count, zip(lines, labels).allSatisfy({ $0.0.hasPrefix($0.1) }) else { return (notes, []) }
            let values = zip(lines, labels).map { String($0.0.dropFirst($0.1.count)) }
            devices.append(IPDevice(name: values[0], address: values[1], mask: values[2], gateway: values[3], note: values[4]))
        }
        let body = String(notes[..<start.lowerBound]) + String(notes[stop.upperBound...])
        return (body.trimmingCharacters(in: .whitespacesAndNewlines), devices)
    }
    static func cleaned(_ devices: [IPDevice]) -> [IPDevice] {
        func line(_ value: String) -> String { value.components(separatedBy: .newlines).joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines) }
        return devices.filter { !$0.isEmpty }.map { item in
            var d = item; d.name = line(d.name); d.address = line(d.address); d.mask = line(d.mask); d.gateway = line(d.gateway); d.note = line(d.note); return d
        }
    }
    static func compose(body: String, devices: [IPDevice]) -> String {
        let entries = cleaned(devices)
        guard !entries.isEmpty else { return body }
        let blocks = entries.map { d in zip(labels, [d.name, d.address, d.mask, d.gateway, d.note]).map { $0.0 + $0.1 }.joined(separator: "\n") }
        let plan = begin + blocks.joined(separator: "\n\n") + end
        return body.isEmpty ? plan : body + "\n\n" + plan
    }
    static func share(title: String, site: String?, devices: [IPDevice]) -> String {
        var sections = ["Adresacja IP — " + title]
        if let site, !site.isEmpty { sections.append("Budowa / obiekt: " + site) }
        for (index, d) in cleaned(devices).enumerated() {
            var lines = ["\(index + 1). \(d.name)", "IP: " + d.address]
            if !d.mask.isEmpty { lines.append("Maska/prefiks: " + d.mask) }
            if !d.gateway.isEmpty { lines.append("Brama: " + d.gateway) }
            if !d.note.isEmpty { lines.append("Opis: " + d.note) }
            sections.append(lines.joined(separator: "\n"))
        }
        return sections.joined(separator: "\n\n")
    }
}

// 3.0: analiza planu (powtórzone adresy, poprawność), import z Excela/CSV i eksport — to samo co Windows (src/ip-plan.js).
extension IPAddressPlan {
    struct Problem: Equatable { let row: Int; let field: String; let text: String; var id: String { "\(row)-\(field)" } }
    private static func line(_ value: String) -> String { value.components(separatedBy: .newlines).joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines) }
    static func validIP(_ value: String) -> Bool {
        let parts = line(value).split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return false }
        return parts.allSatisfy { p in
            guard !p.isEmpty, p.count <= 3, p.allSatisfy(\.isNumber), let n = Int(p), n <= 255 else { return false }
            return p.count == 1 || p.first != "0"
        }
    }
    static func maskOK(_ value: String) -> Bool {
        let m = line(value)
        if m.isEmpty { return true }
        let digits = m.hasPrefix("/") ? String(m.dropFirst()) : m
        if !digits.isEmpty, digits.count <= 2, digits.allSatisfy(\.isNumber) { return (Int(digits) ?? 99) <= 32 }
        guard validIP(m) else { return false }
        let bits = m.split(separator: ".").map { String(Int($0)!, radix: 2) }.map { String(repeating: "0", count: 8 - $0.count) + $0 }.joined()
        return !bits.contains("01")
    }
    /// Adres → numery wierszy (od 0), tylko adresy występujące więcej niż raz.
    static func duplicates(_ devices: [IPDevice]) -> [String: [Int]] {
        var seen: [String: [Int]] = [:]
        for (i, d) in devices.enumerated() { let a = line(d.address); if !a.isEmpty { seen[a, default: []].append(i) } }
        return seen.filter { $0.value.count > 1 }
    }
    static func problems(_ devices: [IPDevice]) -> [Problem] {
        let dup = duplicates(devices)
        var out: [Problem] = []
        for (i, d) in devices.enumerated() where !d.isEmpty {
            let a = line(d.address)
            if a.isEmpty { out.append(Problem(row: i, field: "address", text: "Brak adresu IP")) }
            else if !validIP(a) { out.append(Problem(row: i, field: "address", text: "Niepoprawny adres IPv4")) }
            else if let rows = dup[a] { out.append(Problem(row: i, field: "address", text: "Adres powtarza się w wierszach " + rows.map { String($0 + 1) }.joined(separator: ", "))) }
            if !maskOK(d.mask) { out.append(Problem(row: i, field: "mask", text: "Niepoprawna maska lub prefiks")) }
            if !line(d.gateway).isEmpty && !validIP(d.gateway) { out.append(Problem(row: i, field: "gateway", text: "Niepoprawna brama")) }
        }
        return out
    }
    struct ImportFailure: LocalizedError { let errorDescription: String? }
    private static let heads: [(String, String)] = [
        ("address", "(^|\\s)ip|adres|address"), ("mask", "mask|prefiks|prefix|subnet"), ("gateway", "bram|gateway|gw"),
        ("name", "urz|nazwa|name|device|kamera|opis urz"), ("note", "opis|uwag|note|komentarz|lokaliz|miejsce")
    ]
    private static func matches(_ text: String, _ pattern: String) -> Bool { text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil }
    /// Rozpoznaje nagłówki (Urządzenie/Nazwa, IP/Adres, Maska/Prefiks, Brama, Opis/Uwagi). Bez nagłówka — kolejność kolumn.
    static func fromRows(_ input: [[String]]) throws -> [IPDevice] {
        let rows = input.filter { $0.contains { !line($0).isEmpty } }
        guard let first = rows.first else { return [] }
        let header = first.map(line)
        let isHeader = header.contains { h in !h.isEmpty && !validIP(h) && heads.contains { matches(h, $0.1) } } && !header.contains(where: validIP)
        var map: [String: Int] = [:]
        if isHeader {
            for (i, h) in header.enumerated() {
                for (key, pattern) in heads where map[key] == nil && matches(h, pattern) && !map.values.contains(i) { map[key] = i; break }
            }
        } else { for (i, key) in ["name", "address", "mask", "gateway", "note"].enumerated() { map[key] = i } }
        guard map["address"] != nil else { throw ImportFailure(errorDescription: "Nie znaleziono kolumny z adresem IP. Nazwij ją „IP” lub „Adres IP”.") }
        func cell(_ r: [String], _ key: String) -> String { guard let i = map[key], i < r.count else { return "" }; return line(r[i]) }
        let devices = (isHeader ? Array(rows.dropFirst()) : rows).map { r in
            IPDevice(name: cell(r, "name"), address: cell(r, "address"), mask: cell(r, "mask"), gateway: cell(r, "gateway"), note: cell(r, "note"))
        }.filter { !$0.isEmpty }
        return Array(devices.prefix(2000))
    }
    /// CSV dla polskiego Excela: średniki, cudzysłowy, CRLF (plik zapisywany z BOM).
    static func csv(_ devices: [IPDevice]) -> String {
        func q(_ v: String) -> String { "\"" + v.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
        let rows = [["Urządzenie", "Adres IP", "Maska/prefiks", "Brama", "Opis"]] + cleaned(devices).map { [$0.name, $0.address, $0.mask, $0.gateway, $0.note] }
        return rows.map { $0.map(q).joined(separator: ";") }.joined(separator: "\r\n")
    }
    /// Prosty CSV (średnik lub przecinek) → wiersze.
    static func csvRows(_ text: String) -> [[String]] {
        let clean = text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text
        let sep: Character = (clean.split(separator: "\n").first ?? "").filter { $0 == ";" }.count >= (clean.split(separator: "\n").first ?? "").filter { $0 == "," }.count ? ";" : ","
        var rows: [[String]] = [], row: [String] = [], field = "", quoted = false
        var chars = Array(clean), i = 0
        while i < chars.count {
            let c = chars[i]
            if quoted {
                if c == "\"" { if i + 1 < chars.count && chars[i + 1] == "\"" { field.append("\""); i += 1 } else { quoted = false } } else { field.append(c) }
            } else if c == "\"" { quoted = true }
            else if c == sep { row.append(field); field = "" }
            else if c == "\n" || c == "\r\n" { row.append(field); rows.append(row); row = []; field = "" }
            else if c != "\r" { field.append(c) }
            i += 1
        }
        if !field.isEmpty || !row.isEmpty { row.append(field); rows.append(row) }
        chars = []
        return rows
    }
}
