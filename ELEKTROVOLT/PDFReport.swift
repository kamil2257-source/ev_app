import UIKit

@MainActor
enum PDFReport {
    static func make(_ records: [Record], store: Store) throws -> URL {
        let bounds = CGRect(x: 0, y: 0, width: 595.28, height: 841.89)
        let margin: CGFloat = 42
        let width = bounds.width - 2 * margin
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("EV app-raport-\(UUID().uuidString.prefix(8)).pdf")
        let renderer = UIGraphicsPDFRenderer(bounds: bounds)
        try renderer.writePDF(to: url) { context in
            var y: CGFloat = 70
            var page = 0
            func newPage() {
                context.beginPage(); page += 1; y = 70
                UIImage(named: "BrandPrint")?.draw(in: CGRect(x: 595 - margin - 102, y: 18, width: 102, height: 28))  // kolorowe logo do druku (3.1.2)
                let title = "EV app / INSTALACJE I SERWIS"
                title.draw(at: CGPoint(x: margin, y: 30), withAttributes: [.font: BrandFont.bold(12), .foregroundColor: UIColor.darkGray])
                "\(Date().formatted(date: .abbreviated, time: .shortened)) · strona \(page)".draw(at: CGPoint(x: margin, y: 808), withAttributes: [.font: BrandFont.regular(9), .foregroundColor: UIColor.darkGray])
            }
            func line(_ text: String, size: CGFloat = 11, bold: Bool = false, color: UIColor = .black) {
                let font = bold ? BrandFont.bold(size) : BrandFont.regular(size)
                let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
                if y + size * 1.5 > 780 { newPage() }
                text.draw(at: CGPoint(x: margin, y: y), withAttributes: attributes)
                y += size * 1.5
            }
            func text(_ value: String, size: CGFloat = 11, bold: Bool = false, color: UIColor = .black) {
                let font = bold ? BrandFont.bold(size) : BrandFont.regular(size)
                for paragraph in value.components(separatedBy: "\n") {
                    var current = ""
                    for char in paragraph {
                        let next = current + String(char)
                        if (next as NSString).size(withAttributes: [.font: font]).width > width && !current.isEmpty { line(current, size: size, bold: bold, color: color); current = String(char) } else { current = next }
                    }
                    line(current, size: size, bold: bold, color: color)
                }
            }
            newPage()
            text("Podsumowanie prac", size: 23, bold: true)
            text("Liczba wpisów: \(records.count)"); y += 18
            for entry in records {
                if y > 650 { newPage() }
                text(entry.title, size: 17, bold: true)
                text(entry.isHomeTask ? "\(entry.workspace.rawValue) / \(entry.kind.rawValue)" : "\(entry.workspace.rawValue) / \(entry.kind.rawValue) / \(entry.industry)", color: .darkGray)
                if entry.deviceID != nil { text("Urządzenie: \(store.name(entry.deviceID))") }
                if entry.siteID != nil && !entry.isHomeTask { text("Obiekt: \(store.name(entry.siteID))") }
                if entry.folderID != nil && !entry.isHomeTask { text("Folder: \(store.name(entry.folderID))") }
                if entry.hasDate { text("Termin: \(entry.date.formatted(date: .numeric, time: .omitted))" + (entry.evFields["deadlineTime"]?.stringValue.map { ", " + $0 } ?? "")) }
                if entry.isAction || entry.kind == .work {
                    if entry.workspace == .home && !entry.isHomeTask { text(entry.service ? "Wymaga serwisanta" : "Mogę wykonać sam") }
                    text("Status: " + NoteSharing.statusLabel(entry) + (entry.urgency == "Normalna" ? "" : " · priorytet: \(entry.urgency)"))
                }
                for (label, value) in [("Adres", entry.address), ("Model", entry.model), ("Numer seryjny", entry.serial)] where !value.isEmpty { text("\(label): \(value)") }
                if entry.reminderEnabled && !entry.done { text("Przypomnienie: \(entry.reminderDate.formatted(date: .abbreviated, time: .shortened))") }
                if !entry.important.isEmpty { text("Ważne informacje", bold: true, color: .brown); text(entry.important) }
                let ip = IPAddressPlan.split(entry.notes)
                if !ip.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { text(ip.body.trimmingCharacters(in: .whitespacesAndNewlines)) }
                if !ip.devices.isEmpty {
                    text("Adresacja IP", bold: true)
                    for (i, d) in ip.devices.enumerated() { text("\(i + 1). \(d.name.isEmpty ? "Urządzenie" : d.name) — \(d.address)\(d.mask.isEmpty ? "" : " /" + d.mask)\(d.gateway.isEmpty ? "" : ", brama " + d.gateway)\(d.note.isEmpty ? "" : " · " + d.note)") }
                }
                for point in entry.checkpoints {
                    let label = "\(point.done ? "☑" : "☐") \(point.title)"
                    text(entry.kind == .task ? label : label + " [\(point.service ? "serwisant" : "samodzielnie")]")
                }
                for cost in entry.costs { text("\(cost.labor ? "Robocizna" : "Materiał"): \(cost.title), \(cost.quantity.formatted()) \(cost.unit) × \(currency(cost.price)) = \(currency(cost.total))") }
                if entry.kind == .estimate { text("Netto: \(currency(entry.net)) · VAT \(entry.vat.formatted())% · Brutto: \(currency(entry.gross))", bold: true) }
                for name in entry.photoIDs {
                    guard let image = UIImage(contentsOfFile: store.photoURL(name).path) else { text("Zdjęcie niedostępne: \(name)"); continue }
                    let height = min(CGFloat(240), width * image.size.height / image.size.width)
                    let imageWidth = height * image.size.width / image.size.height
                    if y + height > 780 { newPage() }
                    image.draw(in: CGRect(x: margin, y: y, width: imageWidth, height: height)); y += height + 12
                }
                y += 24
            }
        }
        return url
    }
}
