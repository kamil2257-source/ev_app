import SwiftUI
import PhotosUI
import PencilKit

/// Raport dla klienta (PDF): wykonane prace, zdjęcia przed/po i podpis klienta złożony palcem na ekranie.
/// PDF trafia do załączników obiektu; podział zdjęć zapisuje się w ev.photoPhase — tak samo jak w Windows.
struct ClientReportView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    let siteID: UUID
    @State private var client = ""
    @State private var address = ""
    @State private var signer = ""
    @AppStorage("ev-report-contractor") private var contractor = ""
    @AppStorage("ev-report-contact") private var contact = ""
    @State private var notes = ""
    @State private var works: Set<UUID> = []
    @State private var phases: [String: String] = [:]
    @State private var canvas = PKCanvasView()
    @State private var signed = false
    @State private var picked: [PhotosPickerItem] = []
    @State private var pickedPhase = "after"
    @State private var share: SharedFile?
    @State private var message: String?
    @State private var loaded = false

    private var site: Record? { store.record(siteID) }
    private var linked: [Record] { store.records.filter { ($0.siteID == siteID || $0.id == siteID) && !$0.isHomeModuleRecord } }
    static func when(_ r: Record) -> Date { r.hasDate ? r.date : r.created }
    private var candidates: [Record] {
        linked.filter { ($0.kind == .work || (($0.kind == .task || $0.kind == .inspection || $0.kind == .issue) && $0.done)) }
            .sorted { Self.when($0) > Self.when($1) }
    }
    private var photos: [String] { Array(NSOrderedSet(array: linked.flatMap(\.photoIDs))) as? [String] ?? [] }

    var body: some View {
        NavigationStack {
            Form {
                Section("Klient") {
                    TextField("Klient / obiekt", text: $client)
                    TextField("Adres", text: $address, axis: .vertical)
                }
                Section {
                    if candidates.isEmpty { Text("Brak zakończonych zadań i wykonanych prac w tym obiekcie.").foregroundStyle(.secondary) }
                    ForEach(candidates) { r in
                        Button { if works.contains(r.id) { works.remove(r.id) } else { works.insert(r.id) } } label: {
                            HStack {
                                Image(systemName: works.contains(r.id) ? "checkmark.circle.fill" : "circle").foregroundStyle(Workspace.work.readableAccent)
                                VStack(alignment: .leading) {
                                    Text(r.title).foregroundStyle(.primary)
                                    Text(Self.when(r).formatted(date: .numeric, time: .omitted) + " · " + r.kind.rawValue).font(BrandFont.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                } header: { Text("Wykonane prace · \(works.count)") }
                Section {
                    if photos.isEmpty { Text("Brak zdjęć. Dodaj zdjęcia przed i po pracach.").foregroundStyle(.secondary) }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 8)], spacing: 8) {
                        ForEach(photos, id: \.self) { name in photoTile(name) }
                    }
                    Picker("Nowe zdjęcia jako", selection: $pickedPhase) { Text("Przed").tag("before"); Text("Po").tag("after") }.pickerStyle(.segmented)
                    PhotosPicker(selection: $picked, maxSelectionCount: 12, matching: .images) { Label("Dodaj zdjęcia", systemImage: "camera.on.rectangle") }
                } header: { Text("Zdjęcia przed / po") } footer: { Text("Dotknij zdjęcia, aby zmienić: pominięte → przed → po.") }
                Section {
                    TextField("Firma lub imię i nazwisko", text: $contractor).accessibilityIdentifier("report-contractor")
                    TextField("Telefon, e-mail", text: $contact).keyboardType(.emailAddress).textInputAutocapitalization(.never)
                } header: { Text("Wykonawca") } footer: { Text("Zapamiętane do kolejnych raportów.") }
                Section("Uwagi") { TextField("Uwagi dla klienta, zalecenia…", text: $notes, axis: .vertical).lineLimit(3...10) }
                Section {
                    TextField("Imię i nazwisko podpisującego", text: $signer)
                    SignaturePad(canvas: $canvas, signed: $signed).frame(height: 180)
                        .background(RoundedRectangle(cornerRadius: 12).fill(Color.white))
                        .overlay(alignment: .bottomLeading) { if !signed { Text("Podpis klienta palcem").font(BrandFont.caption).foregroundStyle(.gray).padding(10) } }
                    Button("Wyczyść podpis", role: .destructive) { canvas.drawing = PKDrawing(); signed = false }.disabled(!signed)
                } header: { Text("Podpis klienta") }
                if let message { Section { Text(message).foregroundStyle(.red) } }
            }
            .navigationTitle("Raport dla klienta").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Zamknij") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Utwórz PDF") { create() }.bold().accessibilityIdentifier("report-create") }
            }
            .onAppear(perform: load)
            .onChange(of: picked) { _, items in Task { await add(items) } }
            .sheet(item: $share, onDismiss: { dismiss() }) { ShareSheet(items: [$0.url]) }
        }.tint(Workspace.work.readableAccent)
    }

    private func photoTile(_ name: String) -> some View {
        let phase = phases[name] ?? ""
        return Button {
            phases[name] = phase == "" ? "before" : phase == "before" ? "after" : ""
        } label: {
            ZStack(alignment: .topLeading) {
                if let image = UIImage(contentsOfFile: store.photoURL(name).path) {
                    Image(uiImage: image).resizable().scaledToFill().frame(height: 96).frame(maxWidth: .infinity).clipped()
                } else { Color.gray.frame(height: 96) }
                if !phase.isEmpty {
                    Text(phase == "before" ? "Przed" : "Po").font(BrandFont.caption.bold()).padding(.horizontal, 7).padding(.vertical, 3)
                        .background(Capsule().fill(phase == "before" ? Workspace.home.color : Workspace.work.color)).foregroundStyle(.black).padding(5)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(phase.isEmpty ? Color.clear : Color.white, lineWidth: 2))
            .opacity(phase.isEmpty ? 0.55 : 1)
        }.buttonStyle(.plain)
    }
    private func load() {
        guard !loaded, let site else { return }
        loaded = true
        client = site.title; address = site.address
        if case let .object(saved)? = site.evFields["photoPhase"] { for (k, v) in saved { if let s = v.stringValue { phases[k] = s } } }
        let recent = candidates.filter { Calendar.current.dateComponents([.day], from: Self.when($0), to: Date()).day ?? 99 <= 30 }
        works = Set(recent.map(\.id))
    }
    private func add(_ items: [PhotosPickerItem]) async {
        guard !items.isEmpty, var site else { return }
        var added: [String] = []
        for item in items {
            do { if let data = try await item.loadTransferable(type: Data.self) { added.append(try store.addPhoto(data)) } }
            catch { message = error.localizedDescription }
        }
        picked = []
        guard !added.isEmpty else { return }
        site.photoIDs += added
        for name in added { phases[name] = pickedPhase }
        _ = store.save(site)
    }
    private func create() {
        guard let site else { return }
        let before = photos.filter { phases[$0] == "before" }, after = photos.filter { phases[$0] == "after" }
        let chosen = linked.filter { works.contains($0.id) }.sorted { Self.when($0) < Self.when($1) }
        let signature: UIImage? = signed ? canvas.drawing.image(from: canvas.drawing.bounds.insetBy(dx: -8, dy: -8), scale: 2).withTintColor(.black, renderingMode: .alwaysOriginal) : nil
        do {
            let url = try ClientReportPDF.make(site: site, client: client, address: address, works: chosen, before: before.map(store.photoURL), after: after.map(store.photoURL), notes: notes, signer: signer, signature: signature, contractor: contractor, contact: contact)
            let stored = try store.addAttachment(url)
            var next = site
            var phase: [String: EVJSONValue] = [:]
            if case let .object(saved)? = next.evFields["photoPhase"] { phase = saved }
            for (k, v) in phases { phase[k] = v.isEmpty ? nil : .string(v) }
            var f = next.evFields; f["photoPhase"] = .object(phase); next.evFields = f
            next.attachments.append(stored)
            guard store.saveEdited(next, original: site) else { message = store.error ?? "Nie zapisano raportu."; return }
            share = SharedFile(url: url)
        } catch { message = error.localizedDescription }
    }
}

private struct SignaturePad: UIViewRepresentable {
    @Binding var canvas: PKCanvasView
    @Binding var signed: Bool
    func makeUIView(context: Context) -> PKCanvasView {
        canvas.drawingPolicy = .anyInput
        canvas.tool = PKInkingTool(.pen, color: .black, width: 3)
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.overrideUserInterfaceStyle = .light
        canvas.delegate = context.coordinator
        return canvas
    }
    func updateUIView(_ view: PKCanvasView, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    final class Coordinator: NSObject, PKCanvasViewDelegate {
        let parent: SignaturePad
        init(_ parent: SignaturePad) { self.parent = parent }
        func canvasViewDrawingDidChange(_ view: PKCanvasView) { parent.signed = !view.drawing.strokes.isEmpty }
    }
}

@MainActor
enum ClientReportPDF {
    static func make(site: Record, client: String, address: String, works: [Record], before: [URL], after: [URL], notes: String, signer: String, signature: UIImage?, contractor: String = "", contact: String = "") throws -> URL {
        let safe = site.title.components(separatedBy: CharacterSet(charactersIn: "\\/:*?\"<>|\r\n")).joined(separator: " ").trimmingCharacters(in: .whitespaces).prefix(60)
        let day = Date().formatted(.iso8601.year().month().day())
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("Raport \(safe) \(day).pdf")
        let today = Date().formatted(date: .numeric, time: .omitted)
        let green = UIColor(red: 0.19, green: 0.58, blue: 0.42, alpha: 1), ink = UIColor(red: 0.09, green: 0.17, blue: 0.25, alpha: 1), muted = UIColor(red: 0.31, green: 0.40, blue: 0.50, alpha: 1)
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 595.28, height: 841.89))
        try renderer.writePDF(to: url) { ctx in
            let x: CGFloat = 40, width: CGFloat = 515, bottom: CGFloat = 800
            var y: CGFloat = 0
            func height(_ s: String, _ font: UIFont, _ w: CGFloat) -> CGFloat { ceil((s as NSString).boundingRect(with: CGSize(width: w, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin], attributes: [.font: font], context: nil).height) }
            func draw(_ s: String, _ rect: CGRect, _ font: UIFont, _ color: UIColor = ink) { (s as NSString).draw(with: rect, options: [.usesLineFragmentOrigin], attributes: [.font: font, .foregroundColor: color], context: nil) }
            func newPage() { ctx.beginPage(); y = 40 }
            func need(_ h: CGFloat) { if y + h > bottom { newPage() } }
            func heading(_ s: String) { need(40); y += 12; draw(s, CGRect(x: x, y: y, width: width, height: 20), BrandFont.bold(13), green); y += 22 }
            newPage()
            draw("Raport z wykonanych prac", CGRect(x: x, y: y, width: 360, height: 28), BrandFont.bold(21))
            draw(today, CGRect(x: x, y: y + 30, width: 200, height: 16), BrandFont.regular(11), muted)
            UIImage(named: "BrandPrint")?.draw(in: CGRect(x: x + width - 140, y: y + 3, width: 140, height: 38), blendMode: .normal, alpha: 1)  // kolorowe logo do druku (3.1.2)
            y += 54
            green.setFill(); UIBezierPath(rect: CGRect(x: x, y: y, width: width, height: 3)).fill(); y += 14
            let maker = contractor.trimmingCharacters(in: .whitespaces), reach = contact.trimmingCharacters(in: .whitespaces)
            for (label, value) in [("Klient / obiekt", client.isEmpty ? site.title : client), ("Adres", address), ("Wykonawca", maker), ("Kontakt", reach)] where !value.isEmpty {
                let h = height(value, BrandFont.regular(11), width - 130)
                draw(label, CGRect(x: x, y: y, width: 120, height: 16), BrandFont.regular(11), muted)
                draw(value, CGRect(x: x + 130, y: y, width: width - 130, height: h), BrandFont.regular(11)); y += h + 6
            }
            if !works.isEmpty {
                heading("Wykonane prace")
                let cols: [CGFloat] = [80, 170, width - 250]
                func row(_ values: [String], bold: Bool, fill: UIColor?) {
                    let font = bold ? BrandFont.bold(10) : BrandFont.regular(10)
                    let h = values.enumerated().map { height($0.element, font, cols[$0.offset] - 12) }.max()! + 10
                    need(h)
                    if let fill { fill.setFill(); UIBezierPath(rect: CGRect(x: x, y: y, width: width, height: h)).fill() }
                    var left = x
                    for (i, v) in values.enumerated() { draw(v, CGRect(x: left + 6, y: y + 5, width: cols[i] - 12, height: h), font); left += cols[i] }
                    UIColor(white: 0.85, alpha: 1).setFill(); UIBezierPath(rect: CGRect(x: x, y: y + h - 0.5, width: width, height: 0.5)).fill()
                    y += h
                }
                row(["Data", "Praca", "Opis"], bold: true, fill: UIColor(red: 0.91, green: 0.93, blue: 0.95, alpha: 1))
                for r in works {
                    let desc = String(IPAddressPlan.split(r.notes).body.prefix(600))
                    row([ClientReportView.when(r).formatted(date: .numeric, time: .omitted), r.title, desc], bold: false, fill: nil)
                }
            }
            func gallery(_ title: String, _ urls: [URL]) {
                let images = urls.compactMap { UIImage(contentsOfFile: $0.path) }
                guard !images.isEmpty else { return }
                heading(title)
                let w = (width - 10) / 2, h: CGFloat = 176
                for (i, image) in images.enumerated() {
                    if i % 2 == 0 { need(h + 10) }
                    let rect = CGRect(x: x + CGFloat(i % 2) * (w + 10), y: y, width: w, height: h)
                    let g = ctx.cgContext
                    g.saveGState(); UIBezierPath(roundedRect: rect, cornerRadius: 5).addClip()
                    let scale = max(w / image.size.width, h / image.size.height)
                    let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
                    image.draw(in: CGRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2, width: size.width, height: size.height))
                    g.restoreGState()
                    if i % 2 == 1 || i == images.count - 1 { y += h + 10 }
                }
            }
            gallery("Przed pracami", before)
            gallery("Po pracach", after)
            let trimmed = notes.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                let h = height(trimmed, BrandFont.regular(11), width - 20)
                need(h + 12 + 52 + 130)  // uwagi i podpisy razem — podpisy nie lądują same na nowej stronie
                heading("Uwagi")
                need(h + 12)
                UIColor(red: 0.95, green: 0.96, blue: 0.98, alpha: 1).setFill(); UIBezierPath(rect: CGRect(x: x, y: y, width: width, height: h + 12)).fill()
                green.setFill(); UIBezierPath(rect: CGRect(x: x, y: y, width: 3, height: h + 12)).fill()
                draw(trimmed, CGRect(x: x + 12, y: y + 6, width: width - 20, height: h), BrandFont.regular(11)); y += h + 12
            }
            need(130); y += 30
            draw("Wykonawca" + (maker.isEmpty ? "" : ": " + maker), CGRect(x: x, y: y + 72, width: 220, height: 30), BrandFont.regular(10), muted)
            draw("…………………………………", CGRect(x: x, y: y + 54, width: 200, height: 16), BrandFont.regular(10), muted)
            let sx = x + width - 220
            if let signature {
                let ratio = min(220 / max(signature.size.width, 1), 64 / max(signature.size.height, 1))
                signature.draw(in: CGRect(x: sx, y: y + 66 - signature.size.height * ratio, width: signature.size.width * ratio, height: signature.size.height * ratio))
            } else { draw("…………………………………", CGRect(x: sx, y: y + 54, width: 220, height: 16), BrandFont.regular(10), muted) }
            ink.setFill(); UIBezierPath(rect: CGRect(x: sx, y: y + 68, width: 220, height: 0.7)).fill()
            let who = signer.trimmingCharacters(in: .whitespaces)
            draw("Podpis klienta" + (who.isEmpty ? "" : ": " + who) + " · " + today, CGRect(x: sx, y: y + 72, width: 220, height: 30), BrandFont.regular(10), muted)
        }
        return url
    }
}
