import AVFoundation
import Foundation
import MediaPlayer
import UIKit
import UserNotifications

@_cdecl("CoverShell_Bootstrap")
public func coverShellBootstrap() {
    DispatchQueue.main.async {
        CoverShellController.shared.start()
    }
}

@_cdecl("CoverShell_HandleShake")
public func coverShellHandleShake() {
    DispatchQueue.main.async {
        CoverShellController.shared.handleShakeGesture()
    }
}

/// Manages the ClearFolio decoy window sitting above the host app (e.g., Instagram)
/// and coordinates locking, app-switcher masking, audio silencing, and quick re-lock.
public final class CoverShellController {
    public static let shared = CoverShellController()

    public let lockState = CoverLockState()
    public let passcodeStore = PasscodeStore()
    public let settingsStore = CoverSettingsStore()
    public let documentStore = ScanDocumentStore()

    public private(set) var settings: CoverSettings

    private var hasStarted = false
    private var overlayWindow: UIWindow?
    private var decoyNavigationController: UINavigationController?
    private var quickLockWindow: UIWindow?
    private weak var hostWindow: UIWindow?
    private weak var activeScene: UIWindowScene?

    private init() {
        self.settings = settingsStore.load()
    }

    public func start() {
        guard !hasStarted else {
            ensureOverlayAttached()
            return
        }
        hasStarted = true

        registerLifecycleObservers()
        ensureOverlayAttached()

        // Host apps using UIScene may create their window slightly after didFinishLaunching.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            self?.ensureOverlayAttached()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.ensureOverlayAttached()
        }
        clearBadgeCount()
    }

    public func updateSettings(_ newSettings: CoverSettings) {
        settings = newSettings
        settingsStore.save(newSettings)
        updateQuickLockDotVisibility()
    }

    public func unlock() {
        lockState.unlock()
        clearBadgeCount()

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.captureHostWindowIfNeeded()
            self.updateQuickLockDotVisibility()

            guard let overlay = self.overlayWindow else { return }
            UIView.animate(withDuration: 0.22, animations: {
                overlay.alpha = 0
            }, completion: { _ in
                overlay.isHidden = true
                overlay.alpha = 1
                self.restoreHostWindowKeyFocus()
            })
        }
    }

    public func lock(popToRoot: Bool = true) {
        lockState.lock()
        silenceHostMedia()
        clearBadgeCount()

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.ensureOverlayAttached()
            self.quickLockWindow?.isHidden = true

            if popToRoot {
                self.decoyNavigationController?.dismiss(animated: false)
                self.decoyNavigationController?.popToRootViewController(animated: false)
            }

            guard let overlay = self.overlayWindow else { return }
            overlay.alpha = 1
            overlay.isHidden = false
            overlay.makeKeyAndVisible()
        }
    }

    public func handleShakeGesture() {
        guard lockState.isUnlocked, settings.shakeToLock else { return }
        let generator = UINotificationFeedbackGenerator()
        generator.notificationOccurred(.success)
        lock(popToRoot: true)
    }

    public func presentHiddenOptions(from presenter: UIViewController) {
        let alert = UIAlertController(
            title: "Cover Options",
            message: "Hidden preferences for returning to the host app.",
            preferredStyle: .actionSheet
        )

        let graceLabel = CoverSettings.graceOptions.first {
            $0.seconds == settings.gracePeriodSeconds
        }?.label ?? "\(Int(settings.gracePeriodSeconds))s"

        alert.addAction(UIAlertAction(title: "Auto-Lock: \(graceLabel)", style: .default) { [weak self] _ in
            self?.presentGracePeriodPicker(from: presenter)
        })

        let dotTitle = settings.showQuickLockDot ? "Hide Quick-Lock Dot" : "Show Quick-Lock Dot"
        alert.addAction(UIAlertAction(title: dotTitle, style: .default) { [weak self] _ in
            guard let self else { return }
            var copy = self.settings
            copy.showQuickLockDot.toggle()
            self.updateSettings(copy)
        })

        let shakeTitle = settings.shakeToLock ? "Disable Shake to Lock" : "Enable Shake to Lock"
        alert.addAction(UIAlertAction(title: shakeTitle, style: .default) { [weak self] _ in
            guard let self else { return }
            var copy = self.settings
            copy.shakeToLock.toggle()
            self.updateSettings(copy)
        })

        let shotTitle = settings.lockOnScreenshot ? "Disable Lock on Screenshot" : "Enable Lock on Screenshot"
        alert.addAction(UIAlertAction(title: shotTitle, style: .default) { [weak self] _ in
            guard let self else { return }
            var copy = self.settings
            copy.lockOnScreenshot.toggle()
            self.updateSettings(copy)
        })

        alert.addAction(UIAlertAction(title: "Change Passcode", style: .default) { [weak self] _ in
            self?.presentSetPasscodeFlow(from: presenter, unlockOnSuccess: false)
        })

        alert.addAction(UIAlertAction(title: "Open Host App Now", style: .default) { [weak self] _ in
            self?.unlock()
        })

        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))

        if let popover = alert.popoverPresentationController {
            popover.sourceView = presenter.view
            popover.sourceRect = CGRect(x: presenter.view.bounds.midX, y: presenter.view.bounds.midY, width: 1, height: 1)
        }
        presenter.present(alert, animated: true)
    }

    public func presentSetPasscodeFlow(from presenter: UIViewController, unlockOnSuccess: Bool) {
        let alert = UIAlertController(
            title: passcodeStore.hasPasscode ? "Change Passcode" : "Create Passcode",
            message: "Choose a passcode with at least \(passcodeStore.minimumLength) characters.",
            preferredStyle: .alert
        )
        alert.addTextField { field in
            field.placeholder = "New passcode"
            field.isSecureTextEntry = true
        }
        alert.addTextField { field in
            field.placeholder = "Confirm passcode"
            field.isSecureTextEntry = true
        }
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "Save", style: .default) { [weak self, weak presenter] _ in
            guard let self, let presenter else { return }
            let first = alert.textFields?.first?.text ?? ""
            let second = alert.textFields?.dropFirst().first?.text ?? ""
            do {
                try self.passcodeStore.setPasscode(first, confirm: second)
                if unlockOnSuccess {
                    self.unlock()
                } else {
                    self.showSimpleAlert(on: presenter, title: "Passcode Updated", message: "Your new passcode has been saved.")
                }
            } catch PasscodeError.tooShort(let minLen) {
                self.showSimpleAlert(on: presenter, title: "Too Short", message: "Use at least \(minLen) characters.")
            } catch PasscodeError.mismatch {
                self.showSimpleAlert(on: presenter, title: "Mismatch", message: "Both passcode fields must match.")
            } catch {
                self.showSimpleAlert(on: presenter, title: "Error", message: "Could not save passcode to Keychain.")
            }
        })
        presenter.present(alert, animated: true)
    }

    private func presentGracePeriodPicker(from presenter: UIViewController) {
        let picker = UIAlertController(title: "Auto-Lock Grace Period", message: nil, preferredStyle: .actionSheet)
        for option in CoverSettings.graceOptions {
            let prefix = (settings.gracePeriodSeconds == option.seconds) ? "✓ " : ""
            picker.addAction(UIAlertAction(title: "\(prefix)\(option.label)", style: .default) { [weak self] _ in
                guard let self else { return }
                var copy = self.settings
                copy.gracePeriodSeconds = option.seconds
                self.updateSettings(copy)
            })
        }
        picker.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        if let popover = picker.popoverPresentationController {
            popover.sourceView = presenter.view
            popover.sourceRect = CGRect(x: presenter.view.bounds.midX, y: presenter.view.bounds.midY, width: 1, height: 1)
        }
        presenter.present(picker, animated: true)
    }

    private func showSimpleAlert(on presenter: UIViewController, title: String, message: String) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        presenter.present(alert, animated: true)
    }

    // MARK: - Lifecycle & Privacy Guards

    private func registerLifecycleObservers() {
        let center = NotificationCenter.default

        center.addObserver(
            forName: UIApplication.didFinishLaunchingNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.ensureOverlayAttached()
        }

        center.addObserver(
            forName: UIScene.didActivateNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let self else { return }
            if let scene = notification.object as? UIWindowScene {
                self.attachIfNeeded(to: scene)
            }
            self.handleBecomeActive()
        }

        center.addObserver(
            forName: UIApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.ensureOverlayAttached()
            self?.handleBecomeActive()
        }

        center.addObserver(
            forName: UIScene.willDeactivateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.handleResignActive()
        }

        center.addObserver(
            forName: UIApplication.willResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.handleResignActive()
        }

        center.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.handleResignActive()
        }

        center.addObserver(
            forName: UIApplication.userDidTakeScreenshotNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self, self.lockState.isUnlocked, self.settings.lockOnScreenshot else { return }
            self.lock(popToRoot: true)
        }
    }

    private func handleResignActive() {
        lockState.handleWillResignActive()
        if lockState.isShieldVisible {
            silenceHostMedia()
            clearBadgeCount()
            ensureOverlayAttached()
            quickLockWindow?.isHidden = true
            overlayWindow?.alpha = 1
            overlayWindow?.isHidden = false
            overlayWindow?.makeKeyAndVisible()
        }
    }

    private func handleBecomeActive() {
        let shouldShowHost = lockState.handleDidBecomeActive(gracePeriodSeconds: settings.gracePeriodSeconds)
        if shouldShowHost {
            captureHostWindowIfNeeded()
            overlayWindow?.isHidden = true
            updateQuickLockDotVisibility()
            restoreHostWindowKeyFocus()
        } else {
            ensureOverlayAttached()
            quickLockWindow?.isHidden = true
            overlayWindow?.alpha = 1
            overlayWindow?.isHidden = false
            overlayWindow?.makeKeyAndVisible()
        }
    }

    private func silenceHostMedia() {
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func clearBadgeCount() {
        if #available(iOS 16.0, *) {
            UNUserNotificationCenter.current().setBadgeCount(0) { _ in }
        } else {
            UIApplication.shared.applicationIconBadgeNumber = 0
        }
    }

    // MARK: - Window Management

    private func ensureOverlayAttached() {
        guard let scene = preferredWindowScene() else { return }
        attachIfNeeded(to: scene)
    }

    private func preferredWindowScene() -> UIWindowScene? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first { $0.activationState == .foregroundActive }
            ?? scenes.first { $0.activationState == .foregroundInactive }
            ?? scenes.first
    }

    private func attachIfNeeded(to scene: UIWindowScene) {
        if overlayWindow != nil && activeScene === scene {
            captureHostWindowIfNeeded()
            if lockState.isShieldVisible {
                overlayWindow?.isHidden = false
            }
            return
        }

        activeScene = scene
        captureHostWindowIfNeeded()

        let window = UIWindow(windowScene: scene)
        window.windowLevel = UIWindow.Level(rawValue: UIWindow.Level.statusBar.rawValue - 1)
        window.backgroundColor = .systemGroupedBackground

        let root = ScannerHomeViewController(documentStore: documentStore)
        let nav = UINavigationController(rootViewController: root)
        nav.navigationBar.prefersLargeTitles = true
        window.rootViewController = nav

        self.decoyNavigationController = nav
        self.overlayWindow = window

        if lockState.isShieldVisible {
            window.isHidden = false
            window.makeKeyAndVisible()
        } else {
            window.isHidden = true
        }

        setupQuickLockWindow(in: scene)
    }

    private func captureHostWindowIfNeeded() {
        guard let scene = activeScene ?? preferredWindowScene() else { return }
        if let current = hostWindow, current.windowScene === scene {
            return
        }
        hostWindow = scene.windows.first { candidate in
            candidate !== overlayWindow && candidate !== quickLockWindow && !candidate.isHidden
        } ?? scene.windows.first { candidate in
            candidate !== overlayWindow && candidate !== quickLockWindow
        }
    }

    private func restoreHostWindowKeyFocus() {
        captureHostWindowIfNeeded()
        hostWindow?.makeKeyAndVisible()
    }

    // MARK: - Discreet Quick-Lock Dot

    private func setupQuickLockWindow(in scene: UIWindowScene) {
        let size: CGFloat = 34
        let bounds = scene.coordinateSpace.bounds
        let frame = CGRect(
            x: max(12, bounds.width - size - 10),
            y: max(100, bounds.midY - size / 2),
            width: size,
            height: size
        )

        let window = UIWindow(windowScene: scene)
        window.frame = frame
        window.windowLevel = UIWindow.Level(rawValue: UIWindow.Level.statusBar.rawValue - 0.5)
        window.backgroundColor = .clear
        window.isHidden = true

        let vc = UIViewController()
        vc.view.backgroundColor = .clear

        let dot = UIView(frame: CGRect(x: 0, y: 0, width: size, height: size))
        dot.backgroundColor = UIColor.black.withAlphaComponent(0.32)
        dot.layer.cornerRadius = size / 2
        dot.layer.borderColor = UIColor.white.withAlphaComponent(0.45).cgColor
        dot.layer.borderWidth = 1

        let icon = UIImageView(image: UIImage(systemName: "lock.fill"))
        icon.tintColor = UIColor.white.withAlphaComponent(0.85)
        icon.contentMode = .scaleAspectFit
        icon.frame = CGRect(x: 9, y: 9, width: 16, height: 16)
        dot.addSubview(icon)

        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(quickLockDoubleTapped))
        doubleTap.numberOfTapsRequired = 2
        dot.addGestureRecognizer(doubleTap)

        let pan = UIPanGestureRecognizer(target: self, action: #selector(quickLockDragged(_:)))
        dot.addGestureRecognizer(pan)

        vc.view.addSubview(dot)
        window.rootViewController = vc
        quickLockWindow = window
    }

    private func updateQuickLockDotVisibility() {
        let shouldShow = lockState.isUnlocked && settings.showQuickLockDot
        quickLockWindow?.isHidden = !shouldShow
    }

    @objc private func quickLockDoubleTapped() {
        let generator = UIImpactFeedbackGenerator(style: .medium)
        generator.impactOccurred()
        lock(popToRoot: true)
    }

    @objc private func quickLockDragged(_ gesture: UIPanGestureRecognizer) {
        guard let window = quickLockWindow, let scene = window.windowScene else { return }
        let translation = gesture.translation(in: nil)
        let bounds = scene.coordinateSpace.bounds
        let newX = min(max(8, window.frame.origin.x + translation.x), bounds.width - window.frame.width - 8)
        let newY = min(max(54, window.frame.origin.y + translation.y), bounds.height - window.frame.height - 34)
        window.frame.origin = CGPoint(x: newX, y: newY)
        gesture.setTranslation(.zero, in: nil)
    }
}
