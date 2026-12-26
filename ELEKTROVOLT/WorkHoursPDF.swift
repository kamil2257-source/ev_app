import UIKit

/// Ewidencja godzin (PDF): cały miesiąc zawsze na jednej stronie A4 — podsumowanie, dzień tygodnia,
/// godziny, opis dnia, podpisy. Gdy opisy dni są długie, strona jest proporcjonalnie zmniejszana.
/// Ogólna notatka do miesiąca na osobnej stronie. Ten sam układ co Windows 3.1.
@MainActor
enum WorkHoursPDF {
    private static let ink = UIColor(red: 0.09, green: 0.17, blue: 0.25, alpha: 1)
    private static let muted = UIColor(red: 0.36, green: 0.42, blue: 0.50, alpha: 1)
    private static let line = UIColor(red: 0.86, green: 0.89, blue: 0.92, alpha: 1)
    private static let green = UIColor(red: 0.19, green: 0.58, blue: 0.42, alpha: 1)
    private static let weekdays = ["niedz.", "pon.", "wt.", "śr.", "czw.", "pt.", "sob."]

    struct Day { let index: Int; let weekday: Int; let entry: WorkHours? }

    static func make(records: [Record], year: Int, month: Int, photoURLs: [URL] = []) throws -> URL {
        let count = WorkHours.count(year: year, month: month)
        guard count > 0 else { throw CocoaError(.coderInvalidValue) }
        let keys = (1...count).map { WorkHours.key(year: year, month: month, day: $0) }
        guard !keys.contains(where: { WorkHours.records(records, day: $0).count > 1 }) else { throw CocoaError(.coderInvalidValue) }
        let days = keys.enumerated().map { i, key in
            Day(index: i + 1, weekday: WorkHours.calendar.component(.weekday, from: WorkHours.date(key)!), entry: WorkHours.records(records, day: key).first?.workHours)
        }
        let formatter = DateFormatter(); formatter.locale = Locale(identifier: "pl_PL"); formatter.calendar = WorkHours.calendar; formatter.timeZone = WorkHours.calendar.timeZone; formatter.dateFormat = "LLLL yyyy"
        let title = formatter.string(from: WorkHours.date(keys[0])!).capitalized
        let note = WorkMonthNote.text(records, year: year, month: month).trimmingCharacters(in: .whitespacesAndNewlines)
        // Zdjęcia notatki miesiąca: zmniejszone do 1200 px — ostre w 1/6 strony A4, mały plik PDF.
        let photos: [UIImage] = photoURLs.compactMap { url in
            guard let image = UIImage(contentsOfFile: url.path) else { return nil }
            let scale = min(1, 1200 / max(image.size.width, image.size.height))
            let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
            let format = UIGraphicsImageRendererFormat(); format.scale = 1
            let reduced = UIGraphicsImageRenderer(size: size, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
            return reduced.jpegData(compressionQuality: 0.82).flatMap(UIImage.init(data:))
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Godziny_pracy_\(year)_\(String(format: "%02d", month)).pdf")
        let page = CGRect(x: 0, y: 0, width: 595.28, height: 841.89)
        let margin: CGFloat = 40, contentWidth = page.width - 2 * margin, available = page.height - margin - 52
        // Dopasowanie: im mniejsza skala, tym szersza kolumna opisu (mniej zawijania) — kilka przybliżeń.
        var scale: CGFloat = 1
        for _ in 0..<6 {
            let height = monthPage(days: days, title: title, hasNote: !note.isEmpty || !photos.isEmpty, width: contentWidth / scale, draw: false)
            if height * scale <= available { break }
            scale = max(0.5, scale * available / height * 0.99)
        }
        try UIGraphicsPDFRenderer(bounds: page).writePDF(to: url) { (ctx: UIGraphicsPDFRendererContext) in
            ctx.beginPage()
            let g = ctx.cgContext
            g.saveGState(); g.translateBy(x: margin, y: margin); g.scaleBy(x: scale, y: scale)
            _ = monthPage(days: days, title: title, hasNote: !note.isEmpty || !photos.isEmpty, width: contentWidth / scale, draw: true)
            g.restoreGState()
            footer(1, page: page)
            var pageNumber = 1
            if !note.isEmpty {
            ctx.beginPage()
            pageNumber = 2
            footer(2, page: page)
            g.saveGState(); g.translateBy(x: margin, y: margin)
            var y = header("Notatki do miesiąca", title, width: contentWidth, draw: true)
            let attrs = attributes(10.5, color: ink)
            let pageBottom = page.height - margin - 40
            // Długa notatka: kolejne strony.
            var remaining = note
            while !remaining.isEmpty {
                let fit = fitting(remaining, width: contentWidth - 24, height: pageBottom - y - 24, attrs: attrs)
                let h = height(fit, contentWidth - 24, attrs)
                let box = UIBezierPath(roundedRect: CGRect(x: 0, y: y, width: contentWidth, height: h + 24), cornerRadius: 6); line.setStroke(); box.lineWidth = 0.6; box.stroke()
                (fit as NSString).draw(with: CGRect(x: 12, y: y + 12, width: contentWidth - 24, height: h + 2), options: [.usesLineFragmentOrigin], attributes: attrs, context: nil)
                remaining = String(remaining.dropFirst(fit.count)).trimmingCharacters(in: .whitespacesAndNewlines)
                if !remaining.isEmpty { g.restoreGState(); ctx.beginPage(); pageNumber += 1; footer(pageNumber, page: page); g.saveGState(); g.translateBy(x: margin, y: margin); y = 0 }
            }
            g.restoreGState()
            }
            pageNumber = photoPages(ctx, photos: photos, title: title, page: page, margin: margin, contentWidth: contentWidth, lastPage: pageNumber)
        }
        return url
    }

    /// Zdjęcia: po 6 na stronie (2 kolumny × 3 rzędy), proporcje zachowane, numer w rogu. Zwraca numer ostatniej strony.
    private static func photoPages(_ ctx: UIGraphicsPDFRendererContext, photos: [UIImage], title: String, page: CGRect, margin: CGFloat, contentWidth: CGFloat, lastPage: Int) -> Int {
        let g = ctx.cgContext
        var pageNumber = lastPage
        var index = 0
        while index < photos.count {
            ctx.beginPage(); pageNumber += 1; footer(pageNumber, page: page)
            g.saveGState(); g.translateBy(x: margin, y: margin)
            let last = min(index + 6, photos.count)
            let subtitle = title + " · \(index + 1)–\(last) z \(photos.count)"
            let top: CGFloat = header("Zdjęcia do miesiąca", subtitle, width: contentWidth, draw: true) + 4
            let gap: CGFloat = 10
            let cellW: CGFloat = (contentWidth - gap) / 2
            let free: CGFloat = page.height - 2 * margin - 40 - top - 2 * gap
            let cellH: CGFloat = free / 3
            for k in 0..<(last - index) {
                drawPhoto(photos[index + k], number: index + k + 1, column: k % 2, row: k / 2, top: top, cell: CGSize(width: cellW, height: cellH), gap: gap)
            }
            g.restoreGState()
            index = last
        }
        return pageNumber
    }
    private static func drawPhoto(_ image: UIImage, number: Int, column: Int, row: Int, top: CGFloat, cell size: CGSize, gap: CGFloat) {
        let x: CGFloat = CGFloat(column) * (size.width + gap)
        let y: CGFloat = top + CGFloat(row) * (size.height + gap)
        let cell = CGRect(x: x, y: y, width: size.width, height: size.height)
        let frame = UIBezierPath(roundedRect: cell, cornerRadius: 4)
        UIColor(red: 0.97, green: 0.98, blue: 0.98, alpha: 1).setFill(); frame.fill()
        let s: CGFloat = min(cell.width / image.size.width, cell.height / image.size.height)
        let w: CGFloat = image.size.width * s, h: CGFloat = image.size.height * s
        image.draw(in: CGRect(x: cell.midX - w / 2, y: cell.midY - h / 2, width: w, height: h))
        line.setStroke(); frame.lineWidth = 0.6; frame.stroke()
        (String(number) as NSString).draw(at: CGPoint(x: cell.minX + 5, y: cell.minY + 4), withAttributes: attributes(7.5, bold: true, color: muted))
    }
    private static func attributes(_ size: CGFloat, bold: Bool = false, color: UIColor = ink, align: NSTextAlignment = .left) -> [NSAttributedString.Key: Any] {
        let p = NSMutableParagraphStyle(); p.alignment = align; p.lineBreakMode = .byWordWrapping
        return [.font: bold ? BrandFont.bold(size) : BrandFont.regular(size), .foregroundColor: color, .paragraphStyle: p]
    }
    private static func height(_ s: String, _ w: CGFloat, _ a: [NSAttributedString.Key: Any]) -> CGFloat {
        s.isEmpty ? 0 : ceil((s as NSString).boundingRect(with: CGSize(width: w, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin], attributes: a, context: nil).height)
    }
    private static func fitting(_ s: String, width: CGFloat, height limit: CGFloat, attrs: [NSAttributedString.Key: Any]) -> String {
        if height(s, width, attrs) <= limit { return s }
        var lo = 0, hi = s.count
        while lo < hi { let mid = (lo + hi + 1) / 2; if height(String(s.prefix(mid)), width, attrs) <= limit { lo = mid } else { hi = mid - 1 } }
        let cut = String(s.prefix(max(1, lo)))
        if let space = cut.lastIndex(where: { $0 == " " || $0 == "\n" }), cut.distance(from: cut.startIndex, to: space) > cut.count / 2 { return String(cut[..<space]) }
        return cut
    }
    @discardableResult
    private static func header(_ title: String, _ subtitle: String, width: CGFloat, draw: Bool) -> CGFloat {
        if draw {
            UIImage(named: "BrandPrint")?.draw(in: CGRect(x: 0, y: 0, width: 109, height: 30))  // kolorowe logo do druku (3.1.2)
            (title as NSString).draw(with: CGRect(x: width - 330, y: 0, width: 330, height: 26), options: [.usesLineFragmentOrigin], attributes: attributes(17, bold: true, align: .right), context: nil)
            (subtitle as NSString).draw(with: CGRect(x: width - 330, y: 24, width: 330, height: 16), options: [.usesLineFragmentOrigin], attributes: attributes(9.5, color: muted, align: .right), context: nil)
            green.setFill(); UIBezierPath(rect: CGRect(x: 0, y: 46, width: width, height: 2.2)).fill()
        }
        return 62
    }
    /// Rysuje (lub tylko mierzy) stronę miesiąca w szerokości `width`; zwraca wysokość.
    private static func monthPage(days: [Day], title: String, hasNote: Bool, width: CGFloat, draw: Bool) -> CGFloat {
        var y = header("Ewidencja godzin pracy", title, width: width, draw: draw)
        let total = days.reduce(0) { $0 + ($1.entry?.minutes ?? 0) }
        func count(_ k: String) -> Int { days.filter { $0.entry?.kind == k }.count }
        func plural(_ n: Int) -> String { "\(n) " + (n == 1 ? "dzień" : "dni") }
        let workMinutes = days.filter { $0.entry?.kind == "work" }.reduce(0) { $0 + ($1.entry?.minutes ?? 0) }
        let tiles = [("Suma godzin", WorkHours.format(total) + " h"), ("Dni pracy", plural(count("work")) + " · " + WorkHours.format(workMinutes) + " h"), ("Urlop (U)", plural(count("leave"))), ("Chorobowe (L4)", plural(count("sick"))), ("Dni wolne", plural(count("off")))]
        let weights: [CGFloat] = [1, 1.5, 1, 1, 1], gap: CGFloat = 6, unit = (width - gap * 4) / weights.reduce(0, +)
        if draw {
            var x: CGFloat = 0
            for (i, tile) in tiles.enumerated() {
                let w = unit * weights[i], rect = CGRect(x: x, y: y, width: w, height: 38)
                let path = UIBezierPath(roundedRect: rect, cornerRadius: 4)
                if i == 0 { UIColor(red: 0.92, green: 0.96, blue: 0.94, alpha: 1).setFill(); path.fill() }
                line.setStroke(); path.lineWidth = 0.6; path.stroke()
                (tile.0 as NSString).draw(at: CGPoint(x: x + 7, y: y + 5), withAttributes: attributes(7.5, color: muted))
                (tile.1 as NSString).draw(at: CGPoint(x: x + 7, y: y + 17), withAttributes: attributes(10.5, bold: true))
                x += w + gap
            }
        }
        y += 48
        let cols: [CGFloat] = [0.07, 0.07, 0.20, 0.08].map { $0 * width }, noteX = cols.reduce(0, +), noteW = width - noteX - 8
        let noteAttrs = attributes(7.6, color: UIColor(red: 0.24, green: 0.31, blue: 0.40, alpha: 1))
        func row(_ values: [String], note: String, fill: UIColor?, bold: Bool, textColor: UIColor = ink) -> CGFloat {
            let h = max(15, height(note, noteW, noteAttrs) + 5)
            if draw {
                if let fill { fill.setFill(); UIBezierPath(rect: CGRect(x: 0, y: y, width: width, height: h)).fill() }
                var x: CGFloat = 0
                for (i, v) in values.enumerated() {
                    let align: NSTextAlignment = i < 2 ? .center : i == 3 ? .right : .left
                    (v as NSString).draw(with: CGRect(x: x + 4, y: y + 2.5, width: cols[i] - 8, height: 12), options: [.usesLineFragmentOrigin], attributes: attributes(bold ? 8 : 8.6, bold: bold, color: i == 1 && !bold ? muted : textColor, align: align), context: nil)
                    x += cols[i]
                }
                if !note.isEmpty { (note as NSString).draw(with: CGRect(x: noteX + 4, y: y + 2.5, width: noteW, height: h), options: [.usesLineFragmentOrigin], attributes: noteAttrs, context: nil) }
                line.setFill(); UIBezierPath(rect: CGRect(x: 0, y: y + h - 0.5, width: width, height: 0.5)).fill()
            }
            y += h; return h
        }
        if draw { ("Opis dnia" as NSString).draw(at: CGPoint(x: noteX + 4, y: y + 3), withAttributes: attributes(8, bold: true)) }
        _ = row(["Dzień", "Tydz.", "Godziny / rodzaj dnia", "Godz."], note: "", fill: UIColor(red: 0.91, green: 0.93, blue: 0.96, alpha: 1), bold: true)
        for d in days {
            let weekend = d.weekday == 1 || d.weekday == 7
            let fill: UIColor? = d.entry?.kind == "leave" ? UIColor(red: 0.93, green: 0.95, blue: 0.99, alpha: 1) : d.entry?.kind == "sick" ? UIColor(red: 0.98, green: 0.94, blue: 0.90, alpha: 1) : weekend ? UIColor(white: 0.96, alpha: 1) : nil
            _ = row([String(d.index), weekdays[d.weekday - 1], d.entry?.label ?? (weekend ? "" : "—"), d.entry.map { WorkHours.format($0.minutes) } ?? ""], note: d.entry?.note?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "", fill: fill, bold: false, textColor: weekend && d.entry == nil ? muted : ink)
        }
        _ = row(["", "", "Suma godzin w miesiącu", WorkHours.format(total)], note: "", fill: UIColor(red: 0.96, green: 0.97, blue: 0.98, alpha: 1), bold: true)
        y += 6
        let legend = "U = urlop, L4 = chorobowe. Suma obejmuje godziny do rozliczenia, w tym wpisane godziny urlopu." + (hasNote ? " Notatki i zdjęcia do miesiąca — na kolejnych stronach." : "")
        if draw { (legend as NSString).draw(with: CGRect(x: 0, y: y, width: width, height: 24), options: [.usesLineFragmentOrigin], attributes: attributes(7.8, color: muted), context: nil) }
        y += height(legend, width, attributes(7.8)) + 30
        if draw {
            let w = (width - 60) / 2
            for (i, label) in ["Pracownik", "Przełożony"].enumerated() {
                let x = CGFloat(i) * (w + 60)
                ink.setFill(); UIBezierPath(rect: CGRect(x: x, y: y, width: w, height: 0.8)).fill()
                (label as NSString).draw(at: CGPoint(x: x, y: y + 4), withAttributes: attributes(8.5, color: muted))
            }
        }
        return y + 18
    }
    private static func footer(_ n: Int, page: CGRect) {
        ("EV app" as NSString).draw(at: CGPoint(x: 40, y: page.height - 28), withAttributes: attributes(7.5, color: muted))
        let s = "Strona \(n)" as NSString, w = s.size(withAttributes: attributes(7.5)).width
        s.draw(at: CGPoint(x: page.width - 40 - w, y: page.height - 28), withAttributes: attributes(7.5, color: muted))
    }
}
