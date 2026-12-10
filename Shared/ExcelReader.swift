import Foundation
import Compression

/// Odczyt pierwszego arkusza z plików Excel na iPhonie (bez zewnętrznych bibliotek):
/// .xlsx (Excel 2007–2016+, ZIP + XML) i .xls (Excel 97–2003, BIFF8 w kontenerze CFB).
/// Ten sam wynik co Windows (src/excel-read.cjs): wiersze jako tablice tekstów, puste wiersze pominięte.
enum ExcelReader {
    struct Failure: LocalizedError { let errorDescription: String? }
    static let maxRows = 5000, maxCols = 64

    static func firstSheet(_ data: Data) throws -> [[String]] {
        guard data.count >= 8 else { throw Failure(errorDescription: "Plik jest pusty lub uszkodzony.") }
        guard data.count <= 25 * 1024 * 1024 else { throw Failure(errorDescription: "Plik jest za duży (limit 25 MB).") }
        let b = [UInt8](data)
        if b[0] == 0x50 && b[1] == 0x4B { return try xlsx(b) }
        if u32(b, 0) == 0xE011CFD0 && u32(b, 4) == 0xE11AB1A1 { return try xls(b) }
        throw Failure(errorDescription: "To nie jest plik Excel (.xlsx lub .xls).")
    }

    // MARK: Bajty
    static func u16(_ b: [UInt8], _ o: Int) -> Int { o + 1 < b.count ? Int(b[o]) | Int(b[o + 1]) << 8 : 0 }
    static func u32(_ b: [UInt8], _ o: Int) -> UInt32 { o + 3 < b.count ? UInt32(b[o]) | UInt32(b[o + 1]) << 8 | UInt32(b[o + 2]) << 16 | UInt32(b[o + 3]) << 24 : 0 }
    static func f64(_ b: [UInt8], _ o: Int) -> Double {
        guard o + 7 < b.count else { return 0 }
        var bits: UInt64 = 0
        for i in 0..<8 { bits |= UInt64(b[o + i]) << (8 * UInt64(i)) }
        return Double(bitPattern: bits)
    }

    // MARK: ZIP
    static func zipEntries(_ b: [UInt8]) throws -> [String: [UInt8]] {
        var eocd = -1
        var i = b.count - 22
        while i >= max(0, b.count - 65_557) { if u32(b, i) == 0x06054B50 { eocd = i; break }; i -= 1 }
        guard eocd >= 0 else { throw Failure(errorDescription: "Nie można otworzyć pliku .xlsx.") }
        let count = u16(b, eocd + 10)
        var p = Int(u32(b, eocd + 16))
        var out: [String: [UInt8]] = [:]
        for _ in 0..<count {
            guard u32(b, p) == 0x02014B50 else { break }
            let method = u16(b, p + 10), csize = Int(u32(b, p + 20)), usize = Int(u32(b, p + 24))
            let nlen = u16(b, p + 28), elen = u16(b, p + 30), clen = u16(b, p + 32), local = Int(u32(b, p + 42))
            guard p + 46 + nlen <= b.count else { break }
            let name = String(decoding: b[(p + 46)..<(p + 46 + nlen)], as: UTF8.self)
            p += 46 + nlen + elen + clen
            guard name.hasPrefix("xl/"), u32(b, local) == 0x04034B50 else { continue }
            let start = local + 30 + u16(b, local + 26) + u16(b, local + 28)
            guard start + csize <= b.count, usize <= 60 * 1024 * 1024 else { continue }
            let raw = Array(b[start..<(start + csize)])
            if method == 0 { out[name] = raw }
            else if method == 8 { out[name] = inflate(raw, size: usize) }
        }
        return out
    }
    static func inflate(_ input: [UInt8], size: Int) -> [UInt8] {
        guard size > 0 else { return [] }
        var output = [UInt8](repeating: 0, count: size)
        let written = output.withUnsafeMutableBufferPointer { dst in
            input.withUnsafeBufferPointer { src in
                compression_decode_buffer(dst.baseAddress!, size, src.baseAddress!, input.count, nil, COMPRESSION_ZLIB)
            }
        }
        return Array(output.prefix(written))
    }

    // MARK: XLSX
    static func decode(_ t: String) -> String {
        guard t.contains("&") else { return t }
        var s = t.replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">").replacingOccurrences(of: "&quot;", with: "\"").replacingOccurrences(of: "&apos;", with: "'")
        while let r = s.range(of: "&#(x?[0-9A-Fa-f]+);", options: .regularExpression) {
            let body = String(s[r].dropFirst(2).dropLast())
            let value = body.hasPrefix("x") || body.hasPrefix("X") ? UInt32(body.dropFirst(), radix: 16) : UInt32(body)
            s.replaceSubrange(r, with: value.flatMap(Unicode.Scalar.init).map { String(Character($0)) } ?? "")
        }
        return s.replacingOccurrences(of: "&amp;", with: "&")
    }
    static func matches(_ pattern: String, _ text: String) -> [[String]] {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]) else { return [] }
        let ns = text as NSString
        return re.matches(in: text, range: NSRange(location: 0, length: ns.length)).map { m in
            (0..<m.numberOfRanges).map { m.range(at: $0).location == NSNotFound ? "" : ns.substring(with: m.range(at: $0)) }
        }
    }
    static func textOf(_ xml: String) -> String { matches("<t(?:\\s[^>]*)?>(.*?)</t>", xml).map { decode($0[1]) }.joined() }
    static func column(_ ref: String) -> Int { ref.prefix { $0.isLetter }.unicodeScalars.reduce(0) { $0 * 26 + Int($1.value) - 64 } - 1 }
    static func xlsx(_ b: [UInt8]) throws -> [[String]] {
        let files = try zipEntries(b)
        func text(_ name: String) -> String? { files[name].map { String(decoding: $0, as: UTF8.self) } }
        let shared = text("xl/sharedStrings.xml").map { matches("<si>(.*?)</si>", $0).map { textOf($0[1]) } } ?? []
        var sheetPath = "xl/worksheets/sheet1.xml"
        if let wb = text("xl/workbook.xml"), let rels = text("xl/_rels/workbook.xml.rels"),
           let rid = matches("<sheet\\b[^>]*\\br:id=\"([^\"]+)\"", wb).first?[1],
           let target = matches("<Relationship\\b[^>]*Id=\"" + NSRegularExpression.escapedPattern(for: rid) + "\"[^>]*Target=\"([^\"]+)\"", rels).first?[1] {
            sheetPath = target.hasPrefix("/") ? String(target.dropFirst()) : "xl/" + target.replacingOccurrences(of: "./", with: "")
        }
        guard let sheet = text(sheetPath) else { throw Failure(errorDescription: "Plik .xlsx nie zawiera arkusza.") }
        var rows: [Int: [Int: String]] = [:]
        for (index, rm) in matches("<row\\b([^>]*?)(?:/>|>(.*?)</row>)", sheet).enumerated() {
            let r = (Int(matches("\\br=\"(\\d+)\"", rm[1]).first?[1] ?? "") ?? index + 1) - 1
            guard r < maxRows else { break }
            for cm in matches("<c\\b([^>]*?)(?:/>|>(.*?)</c>)", rm[2]) {
                let attrs = cm[1], body = cm[2]
                let ref = matches("\\br=\"([A-Z]+\\d+)\"", attrs).first?[1]
                let type = matches("\\bt=\"([^\"]+)\"", attrs).first?[1]
                let c = ref.map(column) ?? (rows[r]?.count ?? 0)
                guard c < maxCols else { continue }
                let v = matches("<v>(.*?)</v>", body).first?[1]
                var value = ""
                if type == "s" { value = Int(v ?? "").flatMap { $0 < shared.count ? shared[$0] : nil } ?? "" }
                else if type == "inlineStr" { value = textOf(body) }
                else if type == "b" { value = v == "1" ? "PRAWDA" : "FAŁSZ" }
                else if let v { value = decode(v) }
                rows[r, default: [:]][c] = value
            }
        }
        return normalize(rows)
    }

    // MARK: XLS (CFB + BIFF8)
    static func xls(_ b: [UInt8]) throws -> [[String]] {
        let bad = Failure(errorDescription: "Nie można otworzyć pliku .xls.")
        let shift = u16(b, 0x1E), miniShift = u16(b, 0x20)
        guard (9...12).contains(shift) else { throw bad }
        let ss = 1 << shift, mss = 1 << miniShift
        func sector(_ n: Int) -> Int { 512 + n * ss }
        // FAT z tablicy DIFAT (109 w nagłówku + kolejne sektory DIFAT).
        var difat: [Int] = (0..<109).map { Int(u32(b, 0x4C + $0 * 4)) }.filter { $0 < 0xFFFFFFFA }
        var next = Int(u32(b, 0x44)), guardCount = 0
        while next < 0xFFFFFFFA && guardCount < 1000 {
            let base = sector(next); guard base + ss <= b.count else { break }
            for k in 0..<(ss / 4 - 1) { let v = Int(u32(b, base + k * 4)); if v < 0xFFFFFFFA { difat.append(v) } }
            next = Int(u32(b, base + ss - 4)); guardCount += 1
        }
        var fat: [Int] = []
        for s in difat { let base = sector(s); guard base + ss <= b.count else { continue }; for k in 0..<(ss / 4) { fat.append(Int(u32(b, base + k * 4))) } }
        func chain(_ start: Int) -> [Int] { var out: [Int] = []; var s = start; while s >= 0 && s < fat.count && out.count < 200_000 { out.append(s); let n = fat[s]; if n >= 0xFFFFFFFA { break }; s = n }; return out }
        func read(_ start: Int, size: Int) -> [UInt8] {
            var out: [UInt8] = []; out.reserveCapacity(min(size, b.count))
            for s in chain(start) { let base = sector(s); guard base < b.count else { break }; out.append(contentsOf: b[base..<min(b.count, base + ss)]); if out.count >= size { break } }
            return Array(out.prefix(size))
        }
        let dir = read(Int(u32(b, 0x30)), size: Int.max / 2)
        struct Entry { let name: String; let type: UInt8; let start: Int; let size: Int }
        var entries: [Entry] = []
        var o = 0
        while o + 128 <= dir.count {
            let nlen = min(64, u16(dir, o + 64))
            var units: [UInt16] = []; var k = 0
            while k + 1 < max(0, nlen - 2) { units.append(UInt16(dir[o + k]) | UInt16(dir[o + k + 1]) << 8); k += 2 }
            entries.append(Entry(name: String(decoding: units, as: UTF16.self), type: dir[o + 66], start: Int(u32(dir, o + 116)), size: Int(u32(dir, o + 120))))
            o += 128
        }
        guard let book = entries.first(where: { $0.type == 2 && ($0.name == "Workbook" || $0.name == "Book") }) else { throw Failure(errorDescription: "Plik .xls nie zawiera skoroszytu Excel 97–2003.") }
        var stream: [UInt8]
        if book.size < Int(u32(b, 0x38)), let root = entries.first(where: { $0.type == 5 }) {
            let mini = read(root.start, size: root.size)
            let miniFat = read(Int(u32(b, 0x3C)), size: Int(u32(b, 0x40)) * ss)
            var s = book.start; stream = []
            while s < 0xFFFFFFFA && stream.count < book.size { let base = s * mss; guard base + mss <= mini.count else { break }; stream.append(contentsOf: mini[base..<(base + mss)]); s = Int(u32(miniFat, s * 4)) }
            stream = Array(stream.prefix(book.size))
        } else { stream = read(book.start, size: book.size) }
        return try biff(stream)
    }
    static func biff(_ b: [UInt8]) throws -> [[String]] {
        struct Rec { let type: Int; let offset: Int; let data: ArraySlice<UInt8> }
        var recs: [Rec] = []; var p = 0
        while p + 4 <= b.count { let t = u16(b, p), l = u16(b, p + 2); guard p + 4 + l <= b.count else { break }; recs.append(Rec(type: t, offset: p, data: b[(p + 4)..<(p + 4 + l)])); p += 4 + l }
        var sst: [String] = []
        if let i = recs.firstIndex(where: { $0.type == 0x00FC }) {
            var parts = [Array(recs[i].data)]; var k = i + 1
            while k < recs.count && recs[k].type == 0x003C { parts.append(Array(recs[k].data)); k += 1 }
            sst = readSST(parts)
        }
        guard let sheet = recs.first(where: { $0.type == 0x0085 && $0.data.count >= 6 && Array($0.data)[5] == 0 }),
              let start = Optional(Int(u32(Array(sheet.data), 0))), var k = recs.firstIndex(where: { $0.offset == start }) else { throw Failure(errorDescription: "Plik .xls nie zawiera arkusza.") }
        var rows: [Int: [Int: String]] = [:]
        func put(_ r: Int, _ c: Int, _ v: String) { if r < maxRows && c < maxCols { rows[r, default: [:]][c] = v } }
        k += 1
        while k < recs.count {
            let t = recs[k].type, d = Array(recs[k].data)
            if t == 0x000A { break }
            if t == 0x00FD && d.count >= 10 { let i = Int(u32(d, 6)); put(u16(d, 0), u16(d, 2), i < sst.count ? sst[i] : "") }
            else if t == 0x0203 && d.count >= 14 { put(u16(d, 0), u16(d, 2), num(f64(d, 6))) }
            else if t == 0x027E && d.count >= 10 { put(u16(d, 0), u16(d, 2), num(rk(u32(d, 6)))) }
            else if t == 0x00BD && d.count >= 6 { let r = u16(d, 0), first = u16(d, 2), n = (d.count - 6) / 6; for j in 0..<n { put(r, first + j, num(rk(u32(d, 4 + j * 6 + 2)))) } }
            else if t == 0x0204 && d.count >= 8 { put(u16(d, 0), u16(d, 2), readString(d, 8, u16(d, 6))) }
            else if t == 0x0006 && d.count >= 20 {
                let r = u16(d, 0), c = u16(d, 2)
                if u16(d, 12) != 0xFFFF { put(r, c, num(f64(d, 6))) }
                else if k + 1 < recs.count && recs[k + 1].type == 0x0207 { let s = Array(recs[k + 1].data); put(r, c, readString(s, 2, u16(s, 0))) }
            }
            k += 1
        }
        return normalize(rows)
    }
    static func num(_ v: Double) -> String {
        guard v.isFinite else { return "" }
        if v == v.rounded() && abs(v) < 1e15 { return String(Int64(v)) }
        return String((v * 1e10).rounded() / 1e10)
    }
    static func rk(_ v: UInt32) -> Double {
        let div = v & 1 != 0, isInt = v & 2 != 0
        var n: Double
        if isInt { n = Double(Int32(bitPattern: v) >> 2) } else { n = Double(bitPattern: UInt64(v & 0xFFFFFFFC) << 32) }
        return div ? n / 100 : n
    }
    static func readString(_ d: [UInt8], _ start: Int, _ len: Int) -> String {
        guard start < d.count else { return "" }
        let flags = d[start]; var pos = start + 1
        if flags & 0x08 != 0 { pos += 2 }
        if flags & 0x04 != 0 { pos += 4 }
        return chars(d, pos, len, wide: flags & 0x01 != 0)
    }
    static func chars(_ d: [UInt8], _ pos: Int, _ count: Int, wide: Bool) -> String {
        if wide { var u: [UInt16] = []; var i = pos; while u.count < count && i + 1 < d.count { u.append(UInt16(d[i]) | UInt16(d[i + 1]) << 8); i += 2 }; return String(decoding: u, as: UTF16.self) }
        let end = min(d.count, pos + count); guard pos < end else { return "" }
        return String(d[pos..<end].map { Character(Unicode.Scalar($0)) })
    }
    /// SST z rekordami CONTINUE: znaki mogą przechodzić do kolejnej części z nowym bajtem flag.
    static func readSST(_ parts: [[UInt8]]) -> [String] {
        var out: [String] = []; var part = 0, pos = 8
        let total = parts.first.map { Int(u32($0, 4)) } ?? 0
        func ensure() -> Bool { while part < parts.count && pos >= parts[part].count { part += 1; pos = 0 }; return part < parts.count }
        func bytes(_ n: Int) -> [UInt8] { var n = n; var r: [UInt8] = []; while n > 0 && ensure() { let take = min(n, parts[part].count - pos); r.append(contentsOf: parts[part][pos..<(pos + take)]); pos += take; n -= take }; return r }
        var s = 0
        while s < total && s < 200_000 {
            guard ensure() else { break }
            let head = bytes(3); guard head.count == 3 else { break }
            var len = Int(head[0]) | Int(head[1]) << 8; let flags = head[2]
            var runs = 0, ext = 0
            if flags & 0x08 != 0 { let r = bytes(2); runs = Int(r[0]) | Int(r[1]) << 8 }
            if flags & 0x04 != 0 { let e = bytes(4); ext = Int(u32(e, 0)) }
            var text = ""; var wide = flags & 0x01 != 0
            while len > 0 {
                // Znaki przechodzące do kolejnego rekordu CONTINUE zaczynają się nowym bajtem flag.
                if part < parts.count && pos >= parts[part].count {
                    part += 1; pos = 0
                    guard part < parts.count, !parts[part].isEmpty else { break }
                    wide = parts[part][0] & 0x01 != 0; pos = 1; continue
                }
                guard part < parts.count else { break }
                let available = parts[part].count - pos
                let n = min(len, wide ? available / 2 : available)
                if n <= 0 { pos = parts[part].count; continue }
                let take = wide ? n * 2 : n
                text += chars(Array(parts[part][pos..<(pos + take)]), 0, n, wide: wide)
                pos += take; len -= n
            }
            _ = bytes(runs * 4 + ext); out.append(text); s += 1
        }
        return out
    }
    static func normalize(_ rows: [Int: [Int: String]]) -> [[String]] {
        rows.keys.sorted().compactMap { r in
            guard let cells = rows[r], let last = cells.keys.max() else { return nil }
            let row = (0...last).map { (cells[$0] ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
            return row.contains { !$0.isEmpty } ? row : nil
        }
    }
}
