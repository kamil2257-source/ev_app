import SwiftUI
import VisionKit

/// Arkusz skanera kodów (VisionKit) z ręcznym wpisem jako zapasem.
struct CodeScannerSheet: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    let onCode: (String) -> Void
    @State private var manual = ""
    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                if DataScannerViewController.isSupported && DataScannerViewController.isAvailable {
                    LiveCodeScanner { code in onCode(code); dismiss() }
                        .clipShape(RoundedRectangle(cornerRadius: 18))
                        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Workspace.work.color, lineWidth: 2))
                    Text("Skieruj aparat na kod QR lub kreskowy na tabliczce urządzenia.").font(BrandFont.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                } else {
                    ContentUnavailableView("Skaner niedostępny", systemImage: "qrcode.viewfinder", description: Text("Ten iPhone nie obsługuje skanowania na żywo lub dostęp do aparatu jest wyłączony. Wpisz kod ręcznie."))
                }
                HStack {
                    TextField("Albo wpisz kod ręcznie", text: $manual).textFieldStyle(.roundedBorder).textInputAutocapitalization(.characters).autocorrectionDisabled()
                    Button("Użyj") { onCode(manual); dismiss() }.buttonStyle(.borderedProminent).disabled(manual.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .padding()
            .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Anuluj") { dismiss() } } }
        }.tint(Workspace.work.readableAccent)
    }
}

private struct LiveCodeScanner: UIViewControllerRepresentable {
    let onCode: (String) -> Void
    func makeUIViewController(context: Context) -> DataScannerViewController {
        let controller = DataScannerViewController(recognizedDataTypes: [.barcode()], qualityLevel: .balanced, recognizesMultipleItems: false, isHighFrameRateTrackingEnabled: false, isHighlightingEnabled: true)
        controller.delegate = context.coordinator
        DispatchQueue.main.async { try? controller.startScanning() }
        return controller
    }
    func updateUIViewController(_ controller: DataScannerViewController, context: Context) {}
    static func dismantleUIViewController(_ controller: DataScannerViewController, coordinator: Coordinator) { controller.stopScanning() }
    func makeCoordinator() -> Coordinator { Coordinator(onCode: onCode) }
    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let onCode: (String) -> Void
        var done = false
        init(onCode: @escaping (String) -> Void) { self.onCode = onCode }
        func dataScanner(_ scanner: DataScannerViewController, didAdd items: [RecognizedItem], allItems: [RecognizedItem]) {
            guard !done else { return }
            for item in items { if case let .barcode(code) = item, let value = code.payloadStringValue, !value.isEmpty { done = true; scanner.stopScanning(); onCode(value); return } }
        }
        func dataScanner(_ scanner: DataScannerViewController, didTapOn item: RecognizedItem) {
            if case let .barcode(code) = item, let value = code.payloadStringValue, !done { done = true; onCode(value) }
        }
    }
}
