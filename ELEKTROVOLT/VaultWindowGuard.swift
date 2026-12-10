import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// The observer lives on the window so modal editors, the camera and the browser share one deadline.
@MainActor
final class VaultWindowGuard: NSObject, ObservableObject {
    enum Event { case inactive, background, captured, screenshot, idle, left }
    private weak var window: UIWindow?
    private weak var recognizer: VaultActivityRecognizer?
    private var lock: ((Event) -> Void)?
    var leaveVault: (() -> Void)?
    private var shield: UIView?
    private var timer: Timer?
    private var deadline: TimeInterval?
    private var suspended = false
    var captured: Bool { window?.screen.isCaptured ?? false }

    var canReveal: Bool {
        lock != nil && window?.windowScene?.activationState == .foregroundActive &&
            UIApplication.shared.isProtectedDataAvailable && !captured &&
            (deadline.map { ProcessInfo.processInfo.systemUptime < $0 } ?? true)
    }

    override init() {
        super.init()
        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(willDeactivate(_:)), name: UIScene.willDeactivateNotification, object: nil)
        nc.addObserver(self, selector: #selector(disconnected(_:)), name: UIScene.didDisconnectNotification, object: nil)
        nc.addObserver(self, selector: #selector(didBackground(_:)), name: UIScene.didEnterBackgroundNotification, object: nil)
        nc.addObserver(self, selector: #selector(didActivate(_:)), name: UIScene.didActivateNotification, object: nil)
        nc.addObserver(self, selector: #selector(dataWillLock), name: UIApplication.protectedDataWillBecomeUnavailableNotification, object: nil)
        nc.addObserver(self, selector: #selector(captureChanged), name: UIScreen.capturedDidChangeNotification, object: nil)
        nc.addObserver(self, selector: #selector(screenshot), name: UIApplication.userDidTakeScreenshotNotification, object: nil)
        nc.addObserver(self, selector: #selector(textChanged(_:)), name: UITextField.textDidChangeNotification, object: nil)
        nc.addObserver(self, selector: #selector(textChanged(_:)), name: UITextView.textDidChangeNotification, object: nil)
    }
    func attach(to newWindow: UIWindow) {
        guard newWindow !== window else { return }
        if let recognizer { window?.removeGestureRecognizer(recognizer) }
        removeShield()
        window = newWindow
        let observer = VaultActivityRecognizer(target: nil, action: nil)
        observer.cancelsTouchesInView = false
        observer.delaysTouchesBegan = false
        observer.delaysTouchesEnded = false
        observer.activity = { [weak self] in self?.interacted() }
        newWindow.addGestureRecognizer(observer)
        recognizer = observer
        suspended = newWindow.windowScene?.activationState != .foregroundActive
        refreshShield()
        if captured { lock?(.captured) }
    }
    func enter(_ handler: @escaping (Event) -> Void) {
        lock = handler
        if captured { handler(.captured) }
        refreshShield()
    }
    func leave() {
        let handler = lock
        lock = nil
        stopTimeout()
        handler?(.left)
        removeShield()
    }
    func setSensitive(_ value: Bool) {
        guard value && lock != nil else { stopTimeout(); return }
        if deadline == nil {
            deadline = ProcessInfo.processInfo.systemUptime + 30
            schedule(after: 30)
        }
    }
    func interacted() {
        guard let deadline, lock != nil else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if now >= deadline { expire(); return }
        self.deadline = now + 30
    }
    private func schedule(after seconds: TimeInterval) {
        let newTimer = Timer(timeInterval: seconds, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkDeadline() }
        }
        timer = newTimer
        RunLoop.main.add(newTimer, forMode: .common)
    }
    private func checkDeadline() {
        timer = nil
        guard let deadline else { return }
        let remaining = deadline - ProcessInfo.processInfo.systemUptime
        if remaining <= 0 { expire() } else { schedule(after: remaining) }
    }
    private func expire() {
        stopTimeout()
        lock?(.idle)
    }
    private func stopTimeout() {
        timer?.invalidate(); timer = nil; deadline = nil
    }
    @objc private func textChanged(_ notification: Notification) {
        guard let field = notification.object as? UIView, field.window === window else { return }
        interacted()
    }
    private func owns(_ notification: Notification) -> Bool {
        guard let scene = notification.object as? UIWindowScene else { return false }
        return scene === window?.windowScene
    }
    @objc private func willDeactivate(_ notification: Notification) {
        guard owns(notification) else { return }
        suspended = true; refreshShield(); lock?(.inactive)
    }
    @objc private func disconnected(_ notification: Notification) {
        if owns(notification) { leave(); leaveVault = nil }
    }
    @objc private func didBackground(_ notification: Notification) {
        guard owns(notification) else { return }
        suspended = true; refreshShield(); lock?(.background)
    }
    @objc private func dataWillLock() {
        suspended = true; refreshShield(); lock?(.background)
    }
    @objc private func didActivate(_ notification: Notification) {
        guard owns(notification) else { return }
        suspended = false; refreshShield()
    }
    @objc private func captureChanged() {
        refreshShield()
        if captured { lock?(.captured) }
    }
    @objc private func screenshot() { lock?(.screenshot) }
    @objc private func leaveTapped() { leaveVault?() }
    private func removeShield() { shield?.removeFromSuperview(); shield = nil }
    private func refreshShield() {
        guard let window, lock != nil, suspended || captured else { removeShield(); return }
        removeShield()
        let cover = UIView(frame: window.bounds)
        cover.backgroundColor = .systemBackground
        cover.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        cover.accessibilityViewIsModal = true
        let label = UILabel()
        label.text = captured ? "Sejf ukryty podczas udostępniania ekranu" : "Sejf zablokowany"
        label.font = UIFontMetrics(forTextStyle: .headline).scaledFont(for: BrandFont.semibold(17))
        label.adjustsFontForContentSizeCategory = true
        label.textAlignment = .center
        label.numberOfLines = 0
        let stack = UIStackView(arrangedSubviews: [label])
        stack.axis = .vertical; stack.spacing = 16
        if captured && !suspended {
            let exit = UIButton(type: .system)
            exit.setTitle("Wróć do zadań", for: .normal)
            exit.addTarget(self, action: #selector(leaveTapped), for: .touchUpInside)
            stack.addArrangedSubview(exit)
        }
        stack.translatesAutoresizingMaskIntoConstraints = false
        cover.addSubview(stack)
        NSLayoutConstraint.activate([stack.centerYAnchor.constraint(equalTo: cover.centerYAnchor),
                                    stack.leadingAnchor.constraint(equalTo: cover.leadingAnchor, constant: 20),
                                    stack.trailingAnchor.constraint(equalTo: cover.trailingAnchor, constant: -20)])
        window.addSubview(cover); shield = cover
    }
}

private final class VaultActivityRecognizer: UIGestureRecognizer {
    var activity: (() -> Void)?
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) { activity?() }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) { activity?() }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { activity?(); state = .failed }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { state = .failed }
    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }
}

struct VaultWindowAnchor: UIViewRepresentable {
    let guardState: VaultWindowGuard
    final class Anchor: UIView {
        weak var observer: VaultWindowGuard?
        override func didMoveToWindow() {
            super.didMoveToWindow()
            if let window { observer?.attach(to: window) }
        }
    }
    func makeUIView(context: Context) -> Anchor {
        let view = Anchor()
        view.isUserInteractionEnabled = false
        view.observer = guardState
        return view
    }
    func updateUIView(_ view: Anchor, context: Context) {}
}

@MainActor
enum VaultPasteboard {
    private static var ownedChange: Int?
    static func copy(_ text: String) {
        let board = UIPasteboard.general
        board.setItems([[UTType.utf8PlainText.identifier: text]],
                       options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(30)])
        ownedChange = board.changeCount
    }
    static func clear() {
        let board = UIPasteboard.general
        if let ownedChange, board.changeCount == ownedChange { board.items = [] }
        ownedChange = nil
    }
}
