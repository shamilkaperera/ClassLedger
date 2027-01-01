import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// The lock screen lives in its own window above everything else. An overlay inside the main
/// window would leave open sheets and alerts visible.
@MainActor
final class LockWindow {
    private weak var main: UIWindow?
    private var window: UIWindow?
    private var monitor: TouchMonitor?

    /// Returns true the first time a window is attached.
    func attach(to main: UIWindow, security: AppSecurity) -> Bool {
        guard window == nil, let scene = main.windowScene else { return false }
        self.main = main

        let host = UIHostingController(rootView: LockScreen().environment(security).tint(.brand))
        host.view.accessibilityViewIsModal = true
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .alert + 1
        window.rootViewController = host
        window.isHidden = true
        self.window = window

        monitor = TouchMonitor(window: main) { [weak security] in security?.noteActivity() }
        return true
    }

    func update(isVisible: Bool) {
        guard let window, window.isHidden == isVisible else { return }
        if isVisible {
            main?.endEditing(true)
            window.makeKeyAndVisible()
        } else {
            window.endEditing(true)
            window.isHidden = true
            main?.makeKey()
        }
    }
}

/// Notices touches and typing anywhere, including in sheets, without interfering with them.
@MainActor
final class TouchMonitor: NSObject, UIGestureRecognizerDelegate {
    private let onActivity: () -> Void

    init(window: UIWindow, onActivity: @escaping () -> Void) {
        self.onActivity = onActivity
        super.init()
        let recognizer = PassiveRecognizer(target: nil, action: nil)
        recognizer.onTouch = onActivity
        recognizer.cancelsTouchesInView = false
        recognizer.delaysTouchesEnded = false
        recognizer.delegate = self
        window.addGestureRecognizer(recognizer)
        for name in [UITextField.textDidChangeNotification, UITextView.textDidChangeNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(typed), name: name, object: nil)
        }
    }

    @objc private func typed() { onActivity() }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
}

private final class PassiveRecognizer: UIGestureRecognizer {
    var onTouch: (() -> Void)?

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        onTouch?()
        state = .failed
    }
}

/// Reports the window that a SwiftUI view ends up in.
struct WindowReader: UIViewRepresentable {
    let onWindow: @MainActor (UIWindow) -> Void

    func makeUIView(context: Context) -> ProbeView {
        let view = ProbeView()
        view.onWindow = onWindow
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: ProbeView, context: Context) {}

    final class ProbeView: UIView {
        var onWindow: (@MainActor (UIWindow) -> Void)?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard let window, let onWindow else { return }
            // After the current layout pass, so state can be changed safely.
            Task { @MainActor in onWindow(window) }
        }
    }
}
