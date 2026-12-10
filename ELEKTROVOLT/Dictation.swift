import SwiftUI
import Speech
import AVFoundation

/// Notatki głosowe zamieniane na tekst (polski) — rozpoznawanie mowy Apple, na urządzeniu gdy to możliwe.
@MainActor
final class Dictation: ObservableObject {
    @Published var active = false
    @Published var transcript = ""
    @Published var error: String?
    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "pl-PL"))
    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?

    func toggle() { if active { stop() } else { Task { await start() } } }

    func start() async {
        error = nil; transcript = ""
        let speech = await withCheckedContinuation { c in SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0) } }
        guard speech == .authorized else { error = "Włącz rozpoznawanie mowy: Ustawienia → EV app → Rozpoznawanie mowy."; return }
        guard await AVAudioApplication.requestRecordPermission() else { error = "Włącz mikrofon: Ustawienia → EV app → Mikrofon."; return }
        guard let recognizer, recognizer.isAvailable else { error = "Rozpoznawanie mowy po polsku jest teraz niedostępne. Sprawdź połączenie z internetem."; return }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: .duckOthers)
            try session.setActive(true, options: .notifyOthersOnDeactivation)
            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            request.addsPunctuation = true
            if recognizer.supportsOnDeviceRecognition { request.requiresOnDeviceRecognition = true }
            self.request = request
            let input = engine.inputNode
            input.removeTap(onBus: 0)
            input.installTap(onBus: 0, bufferSize: 1024, format: input.outputFormat(forBus: 0)) { buffer, _ in request.append(buffer) }
            engine.prepare()
            try engine.start()
            active = true
            task = recognizer.recognitionTask(with: request) { [weak self] result, failure in
                Task { @MainActor in
                    guard let self else { return }
                    if let result { self.transcript = result.bestTranscription.formattedString }
                    if failure != nil || result?.isFinal == true { self.finish() }
                }
            }
        } catch { self.error = "Nie udało się uruchomić dyktowania: \(error.localizedDescription)"; finish() }
    }
    func stop() { request?.endAudio(); finish() }
    private func finish() {
        if engine.isRunning { engine.stop() }
        engine.inputNode.removeTap(onBus: 0)
        request?.endAudio(); request = nil
        task?.finish(); task = nil
        active = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}

/// Przycisk mikrofonu: dopisuje dyktowany tekst na końcu notatki.
struct DictationButton: View {
    @StateObject private var dictation = Dictation()
    @Binding var text: String
    let accent: Color
    @State private var base = ""
    var body: some View {
        VStack(alignment: .trailing, spacing: 8) {
            if dictation.active {
                Text(dictation.transcript.isEmpty ? "Słucham… mów po polsku" : "Dyktowanie — dotknij, aby zakończyć")
                    .font(BrandFont.caption).padding(.horizontal, 10).padding(.vertical, 6)
                    .background(.ultraThinMaterial, in: Capsule())
            }
            if let error = dictation.error {
                Text(error).font(BrandFont.caption).padding(8).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10)).frame(maxWidth: 260)
            }
            Button {
                if !dictation.active { base = text }
                dictation.toggle()
            } label: {
                Image(systemName: dictation.active ? "stop.fill" : "mic.fill").font(.title2.bold()).foregroundStyle(.black)
                    .frame(width: 58, height: 58)
                    .background(Circle().fill(dictation.active ? Color.red : accent))
                    .overlay(Circle().stroke(.white.opacity(dictation.active ? 0.9 : 0.35), lineWidth: dictation.active ? 3 : 1))
                    .shadow(color: (dictation.active ? Color.red : accent).opacity(0.5), radius: dictation.active ? 14 : 8)
            }
            .accessibilityLabel(dictation.active ? "Zakończ dyktowanie" : "Dyktuj notatkę")
            .accessibilityIdentifier("note-dictate")
        }
        .onChange(of: dictation.transcript) { _, spoken in
            guard !spoken.isEmpty else { return }
            let separator = base.isEmpty || base.hasSuffix("\n") ? "" : (base.hasSuffix(" ") ? "" : " ")
            text = base + separator + spoken
        }
        .onDisappear { if dictation.active { dictation.stop() } }
    }
}
