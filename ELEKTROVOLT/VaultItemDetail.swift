import SwiftUI
import CryptoKit
import PDFKit
import AVKit
import ImageIO

struct VaultTypedEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var value: VaultItemInfo
    @State private var error: String?
    let save: (VaultItemInfo) throws -> Void
    init(value: VaultItemInfo, save: @escaping (VaultItemInfo) throws -> Void) { _value = State(initialValue: value); self.save = save }
    private var valid: Bool {
        !value.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        (value.kind == .note ? !value.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty :
            !value.number.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }
    var body: some View {
        NavigationStack {
            Form {
                TextField("Nazwa", text: $value.title)
                if value.kind == .card {
                    TextField("Właściciel karty", text: $value.holder).autocorrectionDisabled()
                    SecureField("Numer karty", text: $value.number).keyboardType(.numberPad)
                    TextField("Ważna do (MM/RR)", text: $value.expiry).keyboardType(.numbersAndPunctuation)
                }
                TextField(value.kind == .card ? "Notatka (opcjonalnie)" : "Treść notatki", text: $value.body, axis: .vertical)
                    .lineLimit(4...12).autocorrectionDisabled()
                if let error { Text(error).foregroundStyle(.red) }
            }
            .navigationTitle(value.kind.title)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Anuluj") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Zapisz") {
                    do { try save(value) } catch { self.error = error.localizedDescription }
                }.disabled(!valid) }
            }
        }.privacySensitive()
    }
}

struct VaultItemDetail: View {
    @Environment(\.dismiss) private var dismiss
    let item: VaultItemInfo
    let chunks: [URL]
    let key: SymmetricKey
    let session: VaultFileSession
    let edit: (VaultItemInfo) throws -> Void
    let remove: () throws -> Void
    @State private var preview: URL?
    @State private var thumbnail: UIImage?
    @State private var error: String?
    @State private var revealNumber = false
    @State private var confirmDelete = false
    @State private var editing = false

    private var isDocumentPDF: Bool { (item.name as NSString).pathExtension.lowercased() == "pdf" }
    private var canPreview: Bool { item.kind == .photo || item.kind == .audio || item.kind == .video || (item.kind == .document && isDocumentPDF) }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                if let error { Text(error).foregroundStyle(.red) }
                if item.kind == .note || item.kind == .card {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            if item.kind == .card {
                                LabeledContent("Właściciel", value: item.holder)
                                LabeledContent("Numer", value: revealNumber ? item.number : "•••• " + String(item.number.suffix(4)))
                                Button(revealNumber ? "Ukryj numer" : "Pokaż numer") { revealNumber.toggle() }
                                LabeledContent("Ważna do", value: item.expiry)
                            }
                            Text(item.body).frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    Button("Edytuj") { editing = true }
                } else if !canPreview {
                    Label("Plik zaszyfrowany", systemImage: "lock.doc")
                    Text("Podgląd tego typu dokumentu jest niedostępny.").foregroundStyle(.secondary)
                } else if let thumbnail, item.kind == .photo {
                    Image(uiImage: thumbnail).resizable().scaledToFit().frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let preview {
                    if item.kind == .document { VaultPDFReader(url: preview) }
                    else { VaultMediaPlayer(url: preview) }
                } else if error == nil { ProgressView("Sprawdzanie pliku…") }
                if ![.note, .card].contains(item.kind) {
                    Text(ByteCountFormatter.string(fromByteCount: Int64(item.bytes), countStyle: .file))
                        .font(BrandFont.footnote).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }.padding()
            .navigationTitle(item.title).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Zamknij") { dismiss() } }
                ToolbarItem(placement: .primaryAction) { Button(role: .destructive) { confirmDelete = true } label: { Label("Usuń", systemImage: "trash") } }
            }
            .confirmationDialog("Usunąć ten element z sejfu?", isPresented: $confirmDelete) {
                Button("Usuń", role: .destructive) { do { try remove() } catch { self.error = error.localizedDescription } }
            }
            .sheet(isPresented: $editing) { VaultTypedEditor(value: item, save: edit) }
        }
        .privacySensitive()
        .task {
            guard canPreview else { return }
            do {
                let metadata = item, sources = chunks, dataKey = key, lease = session
                let worker = Task.detached(priority: .userInitiated) {
                    try VaultItemFiles.preview(metadata, chunks: sources, key: dataKey, session: lease)
                }
                let result = try await withTaskCancellationHandler(operation: { try await worker.value }, onCancel: { worker.cancel() })
                do {
                    try Task.checkCancellation(); try session.check()
                    if item.kind == .photo {
                        defer { try? FileManager.default.removeItem(at: result) }
                        guard let source = CGImageSourceCreateWithURL(result as CFURL, nil),
                              let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                                kCGImageSourceCreateThumbnailFromImageAlways: true,
                                kCGImageSourceCreateThumbnailWithTransform: true,
                                kCGImageSourceThumbnailMaxPixelSize: 2400
                              ] as CFDictionary) else { throw VaultItemIssue.unavailable }
                        thumbnail = UIImage(cgImage: cg)
                    } else { preview = result }
                } catch { try? FileManager.default.removeItem(at: result); throw error }
            } catch { if !Task.isCancelled { self.error = error.localizedDescription } }
        }
        .onDisappear(perform: clear)
        .onReceive(NotificationCenter.default.publisher(for: .evVaultDidLock)) { _ in clear(); dismiss() }
    }
    private func clear() {
        thumbnail = nil; revealNumber = false; editing = false
        if let preview { try? FileManager.default.removeItem(at: preview); self.preview = nil }
    }
}

private struct VaultPDFReader: UIViewRepresentable {
    let url: URL
    func makeUIView(context: Context) -> PDFView {
        let view = PDFView(); view.autoScales = true; view.document = PDFDocument(url: url); return view
    }
    func updateUIView(_ view: PDFView, context: Context) {}
    static func dismantleUIView(_ view: PDFView, coordinator: ()) { view.document = nil }
}

private struct VaultMediaPlayer: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        let player = AVPlayer(url: url); player.allowsExternalPlayback = false
        controller.allowsPictureInPicturePlayback = false; controller.player = player
        return controller
    }
    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {}
    static func dismantleUIViewController(_ controller: AVPlayerViewController, coordinator: ()) {
        controller.player?.pause(); controller.player?.replaceCurrentItem(with: nil); controller.player = nil
    }
}
