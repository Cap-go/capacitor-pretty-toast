import UIKit

/// Timer, announcement and haptic settings of a toast that is waiting to be
/// presented. An `update()` in that window replaces them, so the toast is
/// presented with its latest state.
struct ToastPresentationSettings {
    var icon: String
    var duration: Int
    var autoDismiss: Bool
    var disableBackdropSampling: Bool
    var accessibilityAnnouncement: String
    var haptics: Bool
}

extension ToastManager {
    /// Time for a brand-new overlay window to put its collapsed state on screen
    /// before the first toast expands. Only the first toast after launch waits.
    /// 50 ms was not enough on the iOS 26.5 simulator; 250 ms morphs every time.
    static let firstShowDelay: TimeInterval = 0.25

    func schedulePresentation(_ settings: ToastPresentationSettings, isFirstShow: Bool) {
        if pendingPresentation != nil {
            // Replaced during the first-show delay: present the newest toast.
            pendingSettings = settings
        } else if isFirstShow {
            // A new window has never drawn the collapsed pill. Show it collapsed
            // and let SwiftUI commit that frame first, otherwise the first toast
            // after launch pops in instead of growing out of the island.
            overlayWindow?.isHidden = false
            hostingController?.view.setNeedsLayout()
            hostingController?.view.layoutIfNeeded()
            pendingSettings = settings
            let work = DispatchWorkItem { [weak self] in
                guard let self, let settings = self.pendingSettings else { return }
                self.pendingPresentation = nil
                self.pendingSettings = nil
                self.present(settings)
            }
            pendingPresentation = work
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.firstShowDelay, execute: work)
        } else {
            present(settings)
        }
    }

    /// Dismissed before it was presented: never show it, but still report the
    /// dismissal so the JS queue moves on. Returns false when nothing was pending.
    func cancelPendingPresentation(automatic: Bool) -> Bool {
        guard let pending = pendingPresentation else { return false }
        pending.cancel()
        pendingPresentation = nil
        pendingSettings = nil
        DispatchQueue.main.async { [weak self] in
            self?.hideOverlayIfIdle()
            self?.onDismiss?(automatic)
        }
        return true
    }

    private func present(_ settings: ToastPresentationSettings) {
        guard let overlayWindow else { return }
        overlayWindow.isHidden = false
        overlayWindow.isPresented = true
        if !settings.disableBackdropSampling {
            overlayWindow.startBackdropSampling()
        }
        cancelStatusBarRestore()
        hostingController?.isStatusBarHidden = true
        overlayWindow.makeKey()

        armAutoDismiss(autoDismiss: settings.autoDismiss, duration: settings.duration)

        lastAnnouncement = ""
        announceIfChanged(settings.accessibilityAnnouncement)
        lastFeedback = nil
        playFeedbackIfChanged(for: settings.icon, enabled: settings.haptics)
    }
}
