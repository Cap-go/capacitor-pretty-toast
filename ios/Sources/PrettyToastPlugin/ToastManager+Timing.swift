import UIKit

// Auto-dismiss countdown, announcements and haptics for ToastManager.
//
// The countdown pauses while the pill is touched and while the app is
// inactive, then resumes with whatever time was left. Announcements and
// haptics only repeat when an update actually changes the toast (for example
// a loading toast resolving to success).
extension ToastManager {
    // Holding the pill (reading it, or mid-swipe) pauses the countdown.
    func observeInteraction() {
        guard let overlayWindow else { return }

        interactionCancellable = overlayWindow.$isInteracting
            .dropFirst()
            .removeDuplicates()
            .sink { [weak self] isInteracting in
                if isInteracting {
                    self?.pauseAutoDismiss(reason: "touch")
                } else {
                    self?.resumeAutoDismiss(reason: "touch")
                }
            }
    }

    func cancelTimer() {
        autoDismissTimer?.invalidate()
        autoDismissTimer = nil
        autoDismissDeadline = nil
        autoDismissRemaining = nil
    }

    func armAutoDismiss(autoDismiss: Bool, duration: Int) {
        cancelTimer()
        guard autoDismiss && duration > 0 else { return }
        autoDismissRemaining = TimeInterval(duration) / 1000.0
        if overlayWindow?.isInteracting == true {
            autoDismissPauseReasons.insert("touch")
        }
        if UIApplication.shared.applicationState != .active {
            autoDismissPauseReasons.insert("background")
        }
        if autoDismissPauseReasons.isEmpty {
            scheduleAutoDismissTimer()
        }
    }

    func scheduleAutoDismissTimer() {
        guard let remaining = autoDismissRemaining else { return }
        autoDismissTimer?.invalidate()
        autoDismissDeadline = Date().addingTimeInterval(remaining)
        // `.common` mode, like the backdrop sampler: `.default`-mode timers are
        // suspended for as long as the run loop is in `.tracking` mode, which
        // UIKit enters for any active touch/scroll — so a toast triggered while
        // (or dismissed while) the user is scrolling would never time out,
        // jamming every later toast behind it in the queue.
        let timer = Timer(timeInterval: remaining, repeats: false) { [weak self] _ in
            DispatchQueue.main.async {
                self?.dismiss(automatic: true)
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        autoDismissTimer = timer
    }

    func pauseAutoDismiss(reason: String) {
        autoDismissPauseReasons.insert(reason)
        guard let timer = autoDismissTimer, let deadline = autoDismissDeadline else { return }
        timer.invalidate()
        autoDismissTimer = nil
        autoDismissDeadline = nil
        autoDismissRemaining = max(0, deadline.timeIntervalSinceNow)
    }

    func resumeAutoDismiss(reason: String) {
        autoDismissPauseReasons.remove(reason)
        guard autoDismissPauseReasons.isEmpty, autoDismissTimer == nil, autoDismissRemaining != nil else { return }
        // Give the reader a moment after letting go instead of vanishing instantly.
        autoDismissRemaining = max(autoDismissRemaining ?? 0, 1)
        scheduleAutoDismissTimer()
    }

    func announceIfChanged(_ announcement: String) {
        guard !announcement.isEmpty, announcement != lastAnnouncement else { return }
        lastAnnouncement = announcement
        UIAccessibility.post(notification: .announcement, argument: announcement)
    }

    func playFeedbackIfChanged(for symbol: String, enabled: Bool) {
        let kind = ToastFeedbackKind(symbol: symbol)
        defer { lastFeedback = kind }
        guard enabled, let kind, kind != lastFeedback else { return }
        let generator = UINotificationFeedbackGenerator()
        generator.prepare()
        generator.notificationOccurred(kind.feedbackType)
    }
}

/// Which system notification haptic a toast plays, derived from its symbol the
/// same way the icon colours are. Info and loading toasts stay silent.
enum ToastFeedbackKind: Equatable {
    case success
    case warning
    case error

    init?(symbol: String) {
        if symbol.contains("checkmark") {
            self = .success
        } else if symbol.contains("xmark") {
            self = .error
        } else if symbol.contains("exclamationmark") {
            self = .warning
        } else {
            return nil
        }
    }

    var feedbackType: UINotificationFeedbackGenerator.FeedbackType {
        switch self {
        case .success: return .success
        case .warning: return .warning
        case .error: return .error
        }
    }
}
