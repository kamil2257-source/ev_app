import SwiftUI
import UIKit
import WebKit

@MainActor
struct VaultPrivateBrowser: View {
    @Environment(\.dismiss) private var dismiss
    @FocusState private var editingAddress: Bool
    @StateObject private var session: VaultBrowserSession

    init(initialURL: URL? = nil, onDownload: @escaping (URL, String) async throws -> Void) {
        _session = StateObject(wrappedValue: VaultBrowserSession(initialURL: initialURL, importFile: onDownload))
    }

    /// Call at launch as well as before opening a new WebKit session.
    static func purgeInterruptedDownloads() {
        VaultBrowserSession.purgeInterruptedDownloads()
    }

    var body: some View {
        VStack(spacing: 6) {
            HStack {
                Text("Prywatna przeglądarka").font(BrandFont.headline)
                Spacer()
                Button("Zamknij", action: close)
            }.padding(.horizontal)
            HStack {
                TextField("Adres strony", text: $session.address)
                    .textFieldStyle(.roundedBorder).keyboardType(.URL)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .focused($editingAddress).submitLabel(.go).onSubmit(openAddress)
                    .accessibilityLabel("Adres strony")
                Button("Otwórz", action: openAddress)
                    .disabled(!session.ready || session.address.trimmingCharacters(in: .whitespaces).isEmpty)
            }.padding(.horizontal)
            if let message = session.message {
                Text(message).font(BrandFont.footnote)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal)
            }
            if session.loading { ProgressView().controlSize(.small) }
            VaultWebSurface(webView: session.webView)
            HStack {
                Button { session.webView.goBack() } label: { Image(systemName: "chevron.backward") }
                    .disabled(!session.canGoBack).accessibilityLabel("Wstecz")
                Button { session.webView.goForward() } label: { Image(systemName: "chevron.forward") }
                    .disabled(!session.canGoForward).accessibilityLabel("Dalej")
                Spacer()
                Button(action: session.saveCurrentPage) {
                    Label(session.saving ? "Zapisywanie…" : "Pobierz do sejfu", systemImage: "lock.doc")
                }.disabled(!session.canSave || session.saving)
            }.padding(.horizontal)
        }
        .padding(.vertical, 8)
        .privacySensitive()
        .alert("Pobrać plik do sejfu?", isPresented: $session.confirmingDownload) {
            Button("Pobierz") { session.confirmDestination(true) }
            Button("Anuluj", role: .cancel) { session.confirmDestination(false) }
        } message: { Text(session.pendingFilename) }
        .onReceive(NotificationCenter.default.publisher(for: .evVaultDidLock)) { _ in close() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in close() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.protectedDataWillBecomeUnavailableNotification)) { _ in close() }
        .onDisappear { session.end() }
    }

    private func openAddress() {
        editingAddress = false
        session.openAddress()
    }

    private func close() {
        session.end()
        dismiss()
    }
}

private struct VaultWebSurface: UIViewRepresentable {
    let webView: WKWebView
    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ view: WKWebView, context: Context) {}
}

@MainActor
private final class VaultBrowserSession: NSObject, ObservableObject, WKNavigationDelegate, WKDownloadDelegate {
    private struct IncomingFile {
        let url: URL
        let displayName: String
    }

    @Published var address = ""
    @Published private(set) var ready = false
    @Published private(set) var loading = false
    @Published private(set) var saving = false
    @Published private(set) var canSave = false
    @Published private(set) var canGoBack = false
    @Published private(set) var canGoForward = false
    @Published private(set) var message: String?
    @Published var confirmingDownload = false
    private(set) var pendingFilename = ""

    let webView: WKWebView
    private let store: WKWebsiteDataStore
    private var importFile: ((URL, String) async throws -> Void)?
    private var closed = false
    private var activeDownload: WKDownload?
    private var explicitlyRequested = false
    private var destinationDecision: ((Bool) -> Void)?
    private var incoming: IncomingFile?
    private var importTask: Task<Void, Never>?
    private static let downloads = FileManager.default.temporaryDirectory
        .appendingPathComponent("KamLynxPrivateBrowser", isDirectory: true)
    private static var livingDirectories = Set<String>()
    private let directory = VaultBrowserSession.downloads.appendingPathComponent(UUID().uuidString, isDirectory: true)

    init(initialURL: URL?, importFile: @escaping (URL, String) async throws -> Void) {
        self.importFile = importFile
        let configuration = WKWebViewConfiguration()
        let store = WKWebsiteDataStore.nonPersistent()
        configuration.websiteDataStore = store
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        self.store = store
        webView = WKWebView(frame: .zero, configuration: configuration)
        super.init()
        Self.purgeInterruptedDownloads()
        Self.livingDirectories.insert(directory.lastPathComponent)
        webView.allowsLinkPreview = false
        webView.allowsBackForwardNavigationGestures = true
        webView.navigationDelegate = self
        store.httpCookieStore.setCookiePolicy(.disallow) { [weak self] in
            guard let self, !self.closed else { return }
            self.ready = true
            if let url = initialURL, Self.isWebURL(url) {
                self.address = url.absoluteString
                self.openAddress()
            }
        }
    }

    static func purgeInterruptedDownloads() {
        let manager = FileManager.default
        guard let sessions = try? manager.contentsOfDirectory(at: downloads, includingPropertiesForKeys: nil) else { return }
        for url in sessions where UUID(uuidString: url.lastPathComponent) != nil
            && !livingDirectories.contains(url.lastPathComponent) {
            try? manager.removeItem(at: url)
        }
    }

    private static func isWebURL(_ url: URL?) -> Bool {
        guard let url, let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = url.host, !host.isEmpty else { return false }
        return url.user == nil && url.password == nil
    }

    func openAddress() {
        guard ready, !closed else { return }
        let text = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let target = text.contains("://") ? text : "https://" + text
        guard !text.isEmpty, text.rangeOfCharacter(from: .whitespacesAndNewlines) == nil,
              let url = URL(string: target), Self.isWebURL(url) else {
            message = "Podaj adres strony HTTP lub HTTPS."
            return
        }
        message = nil
        webView.load(URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData))
    }

    func saveCurrentPage() {
        guard ready, !closed, !saving, let url = webView.url, Self.isWebURL(url) else { return }
        saving = true
        message = nil
        webView.startDownload(using: URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)) { [weak self] download in
            guard let self, !self.closed else {
                download.cancel { _ in }
                return
            }
            self.receive(download, explicitlyRequested: true)
        }
    }

    func end() {
        guard !closed else { return }
        closed = true
        ready = false
        confirmDestination(false)
        webView.navigationDelegate = nil
        webView.stopLoading()
        webView.isHidden = true
        activeDownload?.delegate = nil
        activeDownload?.cancel { _ in }
        activeDownload = nil
        importTask?.cancel()
        importTask = nil
        importFile = nil
        incoming = nil
        try? FileManager.default.removeItem(at: directory)
        Self.livingDirectories.remove(directory.lastPathComponent)
        store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast) {}
        address = ""
        message = nil
        saving = false
        loading = false
        canSave = false
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard ready, !closed, Self.isWebURL(navigationAction.request.url) else {
            decisionHandler(.cancel)
            return
        }
        if navigationAction.shouldPerformDownload {
            decisionHandler(saving ? .cancel : .download)
        } else if navigationAction.targetFrame == nil {
            decisionHandler(.cancel)
            if navigationAction.navigationType == .linkActivated { webView.load(navigationAction.request) }
        } else {
            decisionHandler(.allow)
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        guard ready, !closed, Self.isWebURL(navigationResponse.response.url) else {
            decisionHandler(.cancel)
            return
        }
        let response = navigationResponse.response as? HTTPURLResponse
        let disposition = response?.value(forHTTPHeaderField: "Content-Disposition")?.lowercased() ?? ""
        let shouldDownload = disposition.hasPrefix("attachment") || !navigationResponse.canShowMIMEType
        // A hidden subframe must not silently insert a document into the vault.
        decisionHandler(shouldDownload ? (navigationResponse.isForMainFrame && !saving ? .download : .cancel) : .allow)
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        loading = true
        canSave = false
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) { updateLocation() }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loading = false
        updateLocation()
    }

    private func updateLocation() {
        guard !closed else { return }
        if let url = webView.url, Self.isWebURL(url) { address = url.absoluteString }
        canGoBack = webView.canGoBack
        canGoForward = webView.canGoForward
        canSave = !loading && Self.isWebURL(webView.url)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        navigationFailed(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        navigationFailed(error)
    }

    private func navigationFailed(_ error: Error) {
        guard !closed else { return }
        loading = false
        updateLocation()
        let failure = error as NSError
        if !saving && !(failure.domain == NSURLErrorDomain && failure.code == NSURLErrorCancelled) {
            message = "Nie udało się otworzyć strony."
        }
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        receive(download)
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        receive(download)
    }

    private func receive(_ download: WKDownload, explicitlyRequested: Bool = false) {
        guard !closed, activeDownload == nil, importTask == nil else {
            download.cancel { _ in }
            return
        }
        saving = true
        loading = false
        updateLocation()
        message = "Pobieranie do sejfu…"
        activeDownload = download
        self.explicitlyRequested = explicitlyRequested
        download.delegate = self
    }

    func download(_ download: WKDownload, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                  decisionHandler: @escaping (WKDownload.RedirectPolicy) -> Void) {
        decisionHandler(!closed && download === activeDownload && Self.isWebURL(request.url) ? .allow : .cancel)
    }

    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String,
                  completionHandler: @escaping (URL?) -> Void) {
        guard !closed, download === activeDownload, Self.isWebURL(response.url) else {
            completionHandler(nil)
            return
        }
        // The server supplies a display label only. The filesystem path is always our UUID.
        let name = (suggestedFilename as NSString).lastPathComponent
            .components(separatedBy: .controlCharacters).joined().trimmingCharacters(in: .whitespacesAndNewlines)
        let filename = name.isEmpty ? "Pobrany plik" : String(name.prefix(180))
        destinationDecision = { [weak self] accepted in
            guard let self, !self.closed, accepted else {
                completionHandler(nil)
                self?.finishFile("Pobieranie anulowano.")
                return
            }
            do {
                try FileManager.default.createDirectory(at: self.directory, withIntermediateDirectories: true,
                                                        attributes: [.protectionKey: FileProtectionType.complete])
                let file = IncomingFile(url: self.directory.appendingPathComponent(UUID().uuidString), displayName: filename)
                self.incoming = file
                completionHandler(file.url)
            } catch {
                self.finishFile("Nie udało się przygotować chronionego pliku.")
                completionHandler(nil)
            }
        }
        if explicitlyRequested {
            confirmDestination(true)
        } else {
            pendingFilename = filename
            confirmingDownload = true
        }
    }

    func confirmDestination(_ accepted: Bool) {
        let decide = destinationDecision
        destinationDecision = nil
        confirmingDownload = false
        pendingFilename = ""
        decide?(accepted)
    }

    func downloadDidFinish(_ download: WKDownload) {
        guard !closed, download === activeDownload, let file = incoming, let importFile else { return }
        importTask = Task { [weak self] in
            guard let self, !self.closed else { return }
            do {
                try FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: file.url.path)
                try Task.checkCancellation()
                try await importFile(file.url, file.displayName)
                if !self.closed { self.finishFile("Zapisano plik w sejfie.") }
            } catch {
                if !self.closed { self.finishFile("Nie udało się zapisać pliku w sejfie.") }
            }
        }
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        guard !closed, download === activeDownload else { return }
        confirmDestination(false)
        finishFile("Pobieranie nie powiodło się.")
    }

    private func finishFile(_ result: String) {
        if let incoming { try? FileManager.default.removeItem(at: incoming.url) }
        incoming = nil
        activeDownload = nil
        importTask = nil
        saving = false
        message = result
    }
}
