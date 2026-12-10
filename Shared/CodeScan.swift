import Foundation

/// Skanowanie kodów QR i kreskowych urządzeń (numer seryjny, model) aparatem iPhone’a — VisionKit.
enum CodeScan {
    struct Parsed: Equatable { var serial: String; var model: String? }
    /// Rozpoznaje typowe etykiety: „SN:…”, „S/N …”, „Serial: …”, „Model: …”, „P/N …”, kody z wieloma liniami lub polami „;”.
    static func parse(_ raw: String) -> Parsed {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = text.components(separatedBy: CharacterSet(charactersIn: "\n\r;|,")).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        func value(_ prefixes: [String]) -> String? {
            for p in parts {
                let lower = p.lowercased()
                for prefix in prefixes where lower.hasPrefix(prefix) {
                    let v = p.dropFirst(prefix.count).trimmingCharacters(in: CharacterSet(charactersIn: " :=#-\t"))
                    if !v.isEmpty { return v }
                }
            }
            return nil
        }
        let serial = value(["serial number", "serial no", "serial", "s/n", "sn", "nr seryjny", "numer seryjny"])
        let model = value(["model", "type", "typ", "p/n", "pn"])
        return Parsed(serial: String((serial ?? (parts.count == 1 ? parts[0] : text)).prefix(120)), model: model.map { String($0.prefix(120)) })
    }
    static func findDevice(_ records: [Record], code: String) -> Record? {
        let parsed = parse(code)
        let keys = Set([parsed.serial, code.trimmingCharacters(in: .whitespacesAndNewlines)].map { $0.lowercased() }.filter { !$0.isEmpty })
        return records.first { $0.kind == .device && keys.contains($0.serial.trimmingCharacters(in: .whitespaces).lowercased()) }
    }
}

