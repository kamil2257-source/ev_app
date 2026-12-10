import SwiftUI
import AVFoundation
import UIKit

enum VaultCaptureMode { case photo, movie, voice }

/// Capture only to this unlock's protected temporary folder. No Photos write API.
struct VaultCapture: UIViewControllerRepresentable {
    let mode: VaultCaptureMode
    let session: VaultFileSession
    let completed: (URL, String) -> Void
    let dismiss: () -> Void
    func makeUIViewController(context: Context) -> VaultCaptureController {
        VaultCaptureController(mode: mode, lease: session, completed: completed, dismiss: dismiss)
    }
    func updateUIViewController(_ uiViewController: VaultCaptureController, context: Context) {}
    static func dismantleUIViewController(_ controller: VaultCaptureController, coordinator: ()) { controller.shutdown() }
}

final class VaultCaptureController: UIViewController, AVCapturePhotoCaptureDelegate, AVCaptureFileOutputRecordingDelegate {
    private let mode: VaultCaptureMode
    private let lease: VaultFileSession
    private let completed: (URL, String) -> Void
    private let closeScreen: () -> Void
    private let camera = AVCaptureSession(), photo = AVCapturePhotoOutput(), movie = AVCaptureMovieFileOutput()
    private let queue = DispatchQueue(label: "EVapp.vault.camera")
    private let button = UIButton(type: .system), status = UILabel()
    private var preview: AVCaptureVideoPreviewLayer?, microphone: AVAudioRecorder?, file: URL?
    private var closed = false, delivered = false, activatedAudio = false
    private var observer: NSObjectProtocol?

    init(mode: VaultCaptureMode, lease: VaultFileSession, completed: @escaping (URL, String) -> Void, dismiss: @escaping () -> Void) {
        self.mode = mode; self.lease = lease; self.completed = completed; self.closeScreen = dismiss
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError("Unavailable") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        if mode != .voice {
            let layer = AVCaptureVideoPreviewLayer(session: camera); layer.videoGravity = .resizeAspect
            view.layer.addSublayer(layer); preview = layer
        }
        status.textColor = .white; status.numberOfLines = 0; status.textAlignment = .center
        status.text = mode == .voice ? "Nagranie głosowe w sejfie" : "Aparat sejfu"
        button.setTitle(mode == .photo ? "Zrób zdjęcie" : "Nagraj", for: .normal); button.isEnabled = false
        button.addTarget(self, action: #selector(capture), for: .touchUpInside)
        let cancel = UIButton(type: .system); cancel.setTitle("Anuluj", for: .normal)
        cancel.addTarget(self, action: #selector(cancelled), for: .touchUpInside)
        let controls = UIStackView(arrangedSubviews: [status, button, cancel]); controls.axis = .vertical; controls.spacing = 10
        controls.backgroundColor = UIColor.black.withAlphaComponent(0.8); controls.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(controls)
        NSLayoutConstraint.activate([controls.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            controls.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            controls.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor)])
        observer = NotificationCenter.default.addObserver(forName: .evVaultDidLock, object: nil, queue: .main) { [weak self] _ in self?.shutdown() }
        Task { await prepare() }
    }
    override func viewDidLayoutSubviews() { super.viewDidLayoutSubviews(); preview?.frame = view.bounds }

    private func prepare() async {
        if mode != .voice, !(await AVCaptureDevice.requestAccess(for: .video)) { status.text = "Brak dostępu do aparatu."; return }
        if mode != .photo, !(await AVCaptureDevice.requestAccess(for: .audio)) { status.text = "Brak dostępu do mikrofonu."; return }
        do {
            try lease.check()
            guard !closed else { return }
            if mode == .voice {
                let audio = AVAudioSession.sharedInstance()
                try audio.setCategory(.record, mode: .default); try audio.setActive(true); activatedAudio = true
            } else {
                guard let device = AVCaptureDevice.default(for: .video) else { throw VaultItemIssue.unavailable }
                let videoInput = try AVCaptureDeviceInput(device: device)
                camera.beginConfiguration()
                do {
                    guard camera.canAddInput(videoInput) else { throw VaultItemIssue.unavailable }
                    camera.addInput(videoInput)
                    if mode == .movie {
                        guard let audio = AVCaptureDevice.default(for: .audio) else { throw VaultItemIssue.unavailable }
                        let input = try AVCaptureDeviceInput(device: audio)
                        guard camera.canAddInput(input) else { throw VaultItemIssue.unavailable }
                        camera.addInput(input)
                    }
                    let output: AVCaptureOutput = mode == .photo ? photo : movie
                    guard camera.canAddOutput(output) else { throw VaultItemIssue.unavailable }
                    camera.addOutput(output)
                    camera.commitConfiguration()
                } catch { camera.commitConfiguration(); throw error }
                let camera = self.camera, session = self.lease
                queue.async { if (try? session.check()) != nil { camera.startRunning() } }
            }
            button.isEnabled = true
        } catch { status.text = "Nie można uruchomić nagrywania na tym urządzeniu." }
    }

    @objc private func capture() {
        do {
            try lease.check(); guard !closed else { return }
            switch mode {
            case .photo:
                button.isEnabled = false
                let format = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.jpeg])
                photo.capturePhoto(with: format, delegate: self)
            case .movie:
                if movie.isRecording { button.isEnabled = false; movie.stopRecording() }
                else {
                    let url = try lease.temporaryFile(ext: "mov"); file = url
                    movie.startRecording(to: url, recordingDelegate: self)
                    button.setTitle("Zakończ i zapisz", for: .normal)
                }
            case .voice:
                if let recorder = microphone, recorder.isRecording, let file {
                    recorder.stop(); finish(file, name: "Nagranie.m4a")
                } else {
                    let url = try lease.temporaryFile(ext: "m4a"); file = url
                    let recorder = try AVAudioRecorder(url: url, settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44100, AVNumberOfChannelsKey: 1])
                    guard recorder.record() else { throw VaultItemIssue.save }
                    microphone = recorder
                    button.setTitle("Zakończ i zapisz", for: .normal)
                }
            }
        } catch { status.text = "Nie udało się zapisać nagrania."; button.isEnabled = false }
    }

    nonisolated func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        let bytes = error == nil ? photo.fileDataRepresentation() : nil
        Task { @MainActor in
            do {
                guard let bytes, !closed else { throw VaultItemIssue.save }
                let url = try lease.temporaryFile(ext: "jpg"); file = url
                try bytes.write(to: url, options: [.atomic, .completeFileProtection])
                finish(url, name: "Zdjęcie.jpg")
            } catch { status.text = "Nie udało się zapisać zdjęcia." }
        }
    }
    nonisolated func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo outputFileURL: URL, from connections: [AVCaptureConnection], error: Error?) {
        let success = error == nil || (error as NSError?)?.userInfo[AVErrorRecordingSuccessfullyFinishedKey] as? Bool == true
        Task { @MainActor in
            guard success, !closed else { try? FileManager.default.removeItem(at: outputFileURL); status.text = "Nagranie przerwano."; return }
            finish(outputFileURL, name: "Film.mov")
        }
    }
    private func finish(_ url: URL, name: String) {
        guard !closed, !delivered, (try? lease.check()) != nil else { try? FileManager.default.removeItem(at: url); return }
        delivered = true; completed(url, name)
    }
    @objc private func cancelled() { shutdown(); closeScreen() }
    func shutdown() {
        guard !closed else { return }
        closed = true
        if let observer { NotificationCenter.default.removeObserver(observer); self.observer = nil }
        if movie.isRecording { movie.stopRecording() }
        microphone?.stop(); microphone = nil
        if activatedAudio { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
        let camera = self.camera
        queue.async { if camera.isRunning { camera.stopRunning() } }
        if let file, !delivered { try? FileManager.default.removeItem(at: file) }
    }
}
