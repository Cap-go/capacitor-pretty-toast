import SwiftUI
import Combine
import UIKit

// The bridge intentionally mirrors the JS payload shape, so the public
// native entrypoints are wider than SwiftLint's default preference.
// swiftlint:disable function_parameter_count
@objc public class ToastManager: NSObject {
    var overlayWindow: PassThroughWindow?
    private var hostingController: CustomHostingView?
    var autoDismissTimer: Timer?
    private var dismissCancellable: AnyCancellable?
    private var swipeDismissCancellable: AnyCancellable?
    private var tapCancellable: AnyCancellable?
    private var actionCancellable: AnyCancellable?
    var interactionCancellable: AnyCancellable?
    // Auto-dismiss countdown state. The timer pauses while the pill is touched
    // and while the app is inactive, then resumes with whatever time was left.
    var autoDismissDeadline: Date?
    var autoDismissRemaining: TimeInterval?
    var autoDismissPauseReasons = Set<String>()
    /// Bumped whenever the countdown is (re)scheduled, paused or cancelled, so a
    /// timer block that was already queued can tell it is stale.
    var autoDismissGeneration = 0
    // What the last show/update announced and which haptic it played, so an
    // update re-announces / re-buzzes only when the toast actually changed.
    var lastAnnouncement = ""
    var lastFeedback: ToastFeedbackKind?
    // Guards against double-firing onDismiss when a programmatic dismiss
    // also trips the Combine subscription on `isPresented`.
    private var isDismissing = false
    // Deferred so the status bar doesn't flash back in mid-collapse, and
    // cancellable so a queued toast keeps it hidden across the handoff.
    private var statusBarRestoreWorkItem: DispatchWorkItem?
    private var imageLoadTask: URLSessionDataTask?
    fileprivate var foregroundObserver: NSObjectProtocol?
    fileprivate var resignActiveObserver: NSObjectProtocol?

    /// Called once the collapse finished. The flag is true when the toast timed out.
    /// Time for a brand-new overlay window to put its collapsed state on screen
    /// before the first toast expands. Only the first toast after launch waits.
    /// 50 ms was not enough on the iOS 26.5 simulator; 250 ms morphs every time.
    private static let firstShowDelay: TimeInterval = 0.25

    @objc public var onDismiss: ((Bool) -> Void)?
    @objc public var onPress: (() -> Void)?
    @objc public var onActionPress: (() -> Void)?

    @objc public func show(
        icon: String,
        iconUri: String,
        title: String,
        message: String,
        duration: Int,
        autoDismiss: Bool,
        enableSwipeDismiss: Bool,
        useDynamicIsland: Bool,
        accentColor: UIColor?,
        strokeColor: UIColor?,
        disableBackdropSampling: Bool,
        actionLabel: String,
        accessibilityAnnouncement: String,
        haptics: Bool
    ) {
        let isFirstShow = overlayWindow == nil
        ensureOverlayWindow()

        guard let overlayWindow else { return }

        let (primary, secondary) = iconColors(for: icon)
        let accent = accentColor.map { Color($0) }
        let stroke = strokeColor.map { Color($0) }

        let toast = Toast(
            symbol: icon,
            symbolFont: .system(size: 35),
            symbolForegroundStyle: (primary, accent ?? secondary),
            title: title,
            message: message,
            customIcon: nil,
            accentOverride: accent,
            strokeOverride: stroke,
            disableBackdropSampling: disableBackdropSampling,
            actionLabel: actionLabel.isEmpty ? nil : actionLabel
        )

        overlayWindow.toast = toast
        overlayWindow.useDynamicIsland = useDynamicIsland
        overlayWindow.enableSwipeDismiss = enableSwipeDismiss
        overlayWindow.wasTapped = false
        overlayWindow.actionTapped = false
        isDismissing = false

        loadCustomIconIfNeeded(uri: iconUri)

        let present = { [weak self] in
            guard let self, let overlayWindow = self.overlayWindow else { return }
            overlayWindow.isHidden = false
            overlayWindow.isPresented = true
            if !disableBackdropSampling {
                overlayWindow.startBackdropSampling()
            }
            self.cancelStatusBarRestore()
            self.hostingController?.isStatusBarHidden = true
            overlayWindow.makeKey()

            self.armAutoDismiss(autoDismiss: autoDismiss, duration: duration)

            self.lastAnnouncement = ""
            self.announceIfChanged(accessibilityAnnouncement)
            self.lastFeedback = nil
            self.playFeedbackIfChanged(for: icon, enabled: haptics)
        }

        if isFirstShow {
            // A new window has never drawn the collapsed pill. Show it collapsed
            // and let SwiftUI commit that frame first, otherwise the first toast
            // after launch pops in instead of growing out of the island.
            overlayWindow.isHidden = false
            hostingController?.view.setNeedsLayout()
            hostingController?.view.layoutIfNeeded()
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.firstShowDelay, execute: present)
        } else {
            present()
        }
    }

    @objc public func update(
        icon: String,
        iconUri: String,
        title: String,
        message: String,
        duration: Int,
        autoDismiss: Bool,
        accentColor: UIColor?,
        strokeColor: UIColor?,
        disableBackdropSampling: Bool,
        actionLabel: String,
        accessibilityAnnouncement: String,
        haptics: Bool
    ) {
        guard let overlayWindow, overlayWindow.isPresented else { return }

        let (primary, secondary) = iconColors(for: icon)
        let accent = accentColor.map { Color($0) }
        let stroke = strokeColor.map { Color($0) }

        // Carry the resolved customIcon forward; loadCustomIconIfNeeded
        // swaps it if the URI changed.
        let previous = overlayWindow.toast
        overlayWindow.toast = Toast(
            symbol: icon,
            symbolFont: .system(size: 35),
            symbolForegroundStyle: (primary, accent ?? secondary),
            title: title,
            message: message,
            customIcon: previous?.customIcon,
            accentOverride: accent,
            strokeOverride: stroke,
            disableBackdropSampling: disableBackdropSampling,
            actionLabel: actionLabel.isEmpty ? nil : actionLabel
        )

        loadCustomIconIfNeeded(uri: iconUri)

        if disableBackdropSampling {
            overlayWindow.stopBackdropSampling()
        } else if overlayWindow.isPresented {
            overlayWindow.startBackdropSampling()
        }

        armAutoDismiss(autoDismiss: autoDismiss, duration: duration)

        // A loading toast turning into "Saved" must be announced and felt too.
        announceIfChanged(accessibilityAnnouncement)
        playFeedbackIfChanged(for: icon, enabled: haptics)
    }

    @objc public func dismiss() {
        dismiss(automatic: false)
    }

    func dismiss(automatic: Bool) {
        cancelTimer()

        guard let overlayWindow, overlayWindow.isPresented, !isDismissing else { return }
        isDismissing = true

        overlayWindow.isPresented = false
        overlayWindow.stopBackdropSampling()
        imageLoadTask?.cancel()
        imageLoadTask = nil
        scheduleStatusBarRestore()

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            self?.hideOverlayIfIdle()
            self?.onDismiss?(automatic)
        }
    }

    // MARK: - Overlay Window

    private func ensureOverlayWindow() {
        guard let windowScene = UIApplication.shared.connectedScenes
                .compactMap({ $0 as? UIWindowScene })
                .first(where: { $0.activationState == .foregroundActive }) else { return }

        if let existing = windowScene.windows.first(where: { $0.tag == 1009 }) as? PassThroughWindow {
            overlayWindow = existing
            hostingController = existing.rootViewController as? CustomHostingView
        } else {
            let window = PassThroughWindow(windowScene: windowScene)
            window.backgroundColor = .clear
            window.isHidden = false
            window.isUserInteractionEnabled = true
            window.tag = 1009
            // One level above the app's own window. At the same level, iOS
            // routes every touch to the app window and never asks this window's
            // `point(inside:)`, so the pill could not be tapped, held or swiped.
            // Still below the status bar, alerts and the keyboard.
            window.windowLevel = UIWindow.Level(rawValue: UIWindow.Level.normal.rawValue + 1)

            let hosting = CustomHostingView(
                rootView: PrettyToastView(window: window)
            )
            hosting.view.backgroundColor = .clear
            window.rootViewController = hosting

            overlayWindow = window
            hostingController = hosting
        }

        observeDismiss()
        observeForeground()
        observeSwipeDismiss()
        observeTap()
        observeAction()
        observeInteraction()
    }

    // Catches swipe-dismissals that flip `isPresented` from outside dismiss().
    private func observeDismiss() {
        guard let overlayWindow else { return }

        dismissCancellable = overlayWindow.$isPresented
            .dropFirst()
            .filter { !$0 }
            .sink { [weak self] _ in
                guard let self, !self.isDismissing else { return }
                self.isDismissing = true
                self.cancelTimer()
                self.overlayWindow?.stopBackdropSampling()
                self.scheduleStatusBarRestore()

                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                    self?.hideOverlayIfIdle()
                    self?.onDismiss?(false)
                }
            }
    }

    private func observeSwipeDismiss() {
        guard let overlayWindow else { return }

        swipeDismissCancellable = overlayWindow.$swipeDismissRequested
            .dropFirst()
            .filter { $0 }
            .sink { [weak self] _ in
                guard let self else { return }
                self.overlayWindow?.swipeDismissRequested = false
                self.dismiss()
            }
    }

    private func observeTap() {
        guard let overlayWindow else { return }

        tapCancellable = overlayWindow.$wasTapped
            .dropFirst()
            .filter { $0 }
            .sink { [weak self] _ in
                guard let self else { return }
                self.overlayWindow?.wasTapped = false
                self.onPress?()
            }
    }

    private func observeAction() {
        guard let overlayWindow else { return }

        actionCancellable = overlayWindow.$actionTapped
            .dropFirst()
            .filter { $0 }
            .sink { [weak self] _ in
                guard let self else { return }
                self.overlayWindow?.actionTapped = false
                self.onActionPress?()
            }
    }

    // MARK: - Helpers

    private func loadCustomIconIfNeeded(uri: String) {
        imageLoadTask?.cancel()
        imageLoadTask = nil

        if uri.isEmpty {
            overlayWindow?.toast?.customIcon = nil
            return
        }

        if let image = imageFromDataURL(uri) {
            if var currentToast = overlayWindow?.toast {
                currentToast.customIcon = image
                overlayWindow?.toast = currentToast
            }
            return
        }

        // file:// URIs load synchronously; remote URLs fall through below.
        if let url = URL(string: uri),
           url.isFileURL,
           let image = UIImage(contentsOfFile: url.path) {
            overlayWindow?.toast?.customIcon = image
            // Reassign the whole struct so @Published fires.
            if var currentToast = overlayWindow?.toast {
                currentToast.customIcon = image
                overlayWindow?.toast = currentToast
            }
            return
        }

        guard let url = URL(string: uri) else { return }

        imageLoadTask = URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            guard let self, let data, let image = UIImage(data: data) else { return }
            DispatchQueue.main.async {
                if var currentToast = self.overlayWindow?.toast {
                    currentToast.customIcon = image
                    self.overlayWindow?.toast = currentToast
                }
            }
        }
        imageLoadTask?.resume()
    }

    private func restoreKeyWindow() {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .first { $0.tag != 1009 && !$0.isHidden }?
            .makeKey()
    }

    // 0.5s ≈ collapse animation (0.35s) + JS round-trip slack so a follow-up
    // show() can cancel this and keep the status bar hidden. Key-window
    // handoff is bundled in to prevent the status bar from fading in
    // behind the shrinking pill.
    private func scheduleStatusBarRestore() {
        statusBarRestoreWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.hostingController?.isStatusBarHidden = false
            self.restoreKeyWindow()
        }
        statusBarRestoreWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    private func cancelStatusBarRestore() {
        statusBarRestoreWorkItem?.cancel()
        statusBarRestoreWorkItem = nil
    }

    private func imageFromDataURL(_ uri: String) -> UIImage? {
        guard uri.starts(with: "data:"),
              let commaIndex = uri.firstIndex(of: ",") else {
            return nil
        }

        let metadata = String(uri[..<commaIndex])
        let encodedPayload = String(uri[uri.index(after: commaIndex)...])

        if metadata.contains(";base64"),
           let data = Data(base64Encoded: encodedPayload) {
            return UIImage(data: data)
        }

        let payload = encodedPayload.removingPercentEncoding ?? encodedPayload
        return UIImage(data: Data(payload.utf8))
    }

    deinit {
        // deinit may run off-main; Timer/UIWindow teardown must happen on
        // main, so hop over before breaking the retain cycle.
        let window = overlayWindow
        let dismissCancel = dismissCancellable
        let swipeDismissCancel = swipeDismissCancellable
        let tapCancel = tapCancellable
        let actionCancel = actionCancellable
        let interactionCancel = interactionCancellable
        let timer = autoDismissTimer
        let workItem = statusBarRestoreWorkItem
        let loadTask = imageLoadTask
        if let foregroundObserver {
            NotificationCenter.default.removeObserver(foregroundObserver)
        }
        if let resignActiveObserver {
            NotificationCenter.default.removeObserver(resignActiveObserver)
        }
        DispatchQueue.main.async {
            timer?.invalidate()
            workItem?.cancel()
            dismissCancel?.cancel()
            swipeDismissCancel?.cancel()
            tapCancel?.cancel()
            actionCancel?.cancel()
            interactionCancel?.cancel()
            loadTask?.cancel()
            window?.stopBackdropSampling()
            // Break the window ↔ hosting controller ↔ PrettyToastView cycle
            // so the window can actually deallocate.
            window?.rootViewController = nil
            window?.isHidden = true
        }
    }

    private func iconColors(for symbol: String) -> (Color, Color) {
        if symbol.contains("checkmark") {
            return (.white, .green)
        } else if symbol.contains("xmark") {
            return (.white, .red)
        } else if symbol.contains("exclamation") {
            return (.white, .orange)
        } else if symbol.contains("info") {
            return (.white, .blue)
        } else if symbol.contains("heart") {
            return (.white, .pink)
        } else if symbol.contains("arrow") {
            return (.white, .blue)
        } else {
            return (.white, .gray)
        }
    }
}
// swiftlint:enable function_parameter_count

extension ToastManager {
    // A toast dismissed while the app is in the background (its timer still
    // fires when the app keeps running, e.g. a workout or a live activity)
    // flips `isPresented` without SwiftUI ever rendering the collapse, so the
    // expanded pill stays drawn on return. `point(inside:)` already passes
    // touches through once `isPresented` is false, which left that ghost pill
    // impossible to tap or swipe away. Hiding the idle window removes it.
    //
    // The countdown also pauses while the app is inactive (app switcher, a call,
    // Control Center, backgrounded): a toast should not time out unseen, and an
    // overdue Timer would otherwise fire the instant the user comes back.
    fileprivate func observeForeground() {
        guard foregroundObserver == nil else { return }
        foregroundObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.hideOverlayIfIdle()
            self?.resumeAutoDismiss(reason: "background")
        }
        resignActiveObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.willResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.pauseAutoDismiss(reason: "background")
        }
    }

    fileprivate func hideOverlayIfIdle() {
        guard let overlayWindow, !overlayWindow.isPresented else { return }
        overlayWindow.isHidden = true
    }
}
