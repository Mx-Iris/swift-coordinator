#if canImport(UIKit)

import UIKit
import OSLog
import SwiftCoordinator

///
/// What a view controller presents, while the content of the window it is in is replaced.
///
/// It can be on its way out already, when the user has just closed it for example. UIKit refuses to
/// dismiss it once more then, but calls the completion handler all the same, long before it is gone.
/// So this looks at the presentation itself until it has ended, and only dismisses what is staying.
///
/// Nor does it rely on UIKit's transition coordinator to report the end, whose handlers UIKit can
/// drop. Every wait here has a limit instead.
///
@MainActor
final class ReplacedPresentation {
    /// The time between two looks, in seconds.
    private static let lookInterval: TimeInterval = 0.01

    private static let lookIntervalInNanoseconds = UInt64(lookInterval * 1_000_000_000)

    /// How often to look for the end of the presentation, about ten seconds. Longer than any
    /// animation is meant to take. The time the user drags a sheet down does not count. Also limits
    /// how long to wait for UIKit's answer to a dismissal.
    var maximumDismissalLookCount = 1000

    /// How often to look while the user drags, about a minute.
    var maximumInteractionLookCount = 6000

    /// How often to look for the end of a window that UIKit has made for the presentation, about two
    /// seconds.
    private static let maximumWindowLookCount = 200

    let presentedViewController: UIViewController

    private let presentingViewController: UIViewController

    /// The window UIKit has made for the presentation: on Mac Catalyst a sheet has one of its own.
    /// Weak, because nothing says that it is gone except its release. `nil` when the presentation
    /// is in the window of the presenting view controller, which stays.
    private weak var ownWindow: UIWindow?

    private var dismissalLookCount = 0
    private var interactionLookCount = 0

    ///
    /// Create it before the content is replaced: UIKit begins to dismiss what the outgoing root
    /// view controller presents by itself then.
    ///
    /// - Parameters:
    ///   - presentingViewController: The view controller that presents.
    ///   - window: The window whose content is replaced. It stays, so nothing waits for its end.
    ///
    /// - Returns: `nil` when `presentingViewController` presents nothing.
    ///
    init?(startedBy presentingViewController: UIViewController, whileReplacingContentOf window: UIWindow) {
        guard let presentedViewController = presentingViewController.presentedViewController else { return nil }
        self.presentingViewController = presentingViewController
        self.presentedViewController = presentedViewController
        self.ownWindow = Self.ownWindow(of: presentedViewController, startedBy: presentingViewController, whileReplacingContentOf: window)
    }

    ///
    /// UIKit presents in the window of the presenting view controller, unless it makes one. The
    /// presenting view can be in no window meanwhile, since a full-screen presentation takes it out.
    /// The window is still the one with the root view controller that the chain of presentations
    /// starts at.
    ///
    /// The presented view can be in `replacedWindow` already, as its content, when it is made that a
    /// second time before the presentation has ended. The container of the presentation still tells
    /// where that is then.
    ///
    private static func ownWindow(
        of presentedViewController: UIViewController,
        startedBy presentingViewController: UIViewController,
        whileReplacingContentOf replacedWindow: UIWindow
    ) -> UIWindow? {
        var presentationWindow = presentedViewController.viewIfLoaded?.window
        if presentationWindow == nil || presentationWindow === replacedWindow {
            presentationWindow = presentedViewController.presentationController?.containerView?.window
        }
        guard let presentationWindow,
              presentationWindow !== replacedWindow,
              presentationWindow !== presentingViewController.viewIfLoaded?.window
        else { return nil }
        var rootViewController = presentingViewController
        while let lowerViewController = rootViewController.presentingViewController ?? rootViewController.parent {
            rootViewController = lowerViewController
        }
        return presentationWindow.rootViewController === rootViewController ? nil : presentationWindow
    }

    // MARK: The presentation

    /// Ends the presentation without animation, or waits for a dismissal in progress, and calls
    /// `completion` once UIKit does not list it any more: before returning when that is so already.
    func end(completion: @escaping PresentationHandler) {
        guard isInPlace else {
            completion()
            return
        }
        guard !presentedViewController.isBeingDismissed else {
            lookAgainSoon(completion: completion)
            return
        }
        let dismissalCompletion = FallbackCompletion {
            guard self.isInPlace else {
                completion()
                return
            }
            // Refused, because of a transition in progress.
            self.lookAgainSoon(completion: completion)
        }
        dismissalCompletion.expire(after: TimeInterval(maximumDismissalLookCount) * Self.lookInterval) {
            self.giveUp(completion: completion)
        }
        presentingViewController.dismiss(animated: false) {
            dismissalCompletion.fulfill()
        }
    }

    private var isInPlace: Bool {
        presentingViewController.presentedViewController === presentedViewController
    }

    private var transitionCoordinator: (any UIViewControllerTransitionCoordinator)? {
        presentedViewController.transitionCoordinator ?? presentingViewController.transitionCoordinator
    }

    /// Waits for the transition in progress, and ends the presentation if that has not: it can have
    /// been the one that presents, or a dismissal that the user has cancelled.
    private func lookAgainSoon(completion: @escaping PresentationHandler) {
        Task {
            repeat {
                if transitionCoordinator?.isInteractive == true {
                    interactionLookCount += 1
                } else {
                    dismissalLookCount += 1
                }
                guard dismissalLookCount < maximumDismissalLookCount, interactionLookCount < maximumInteractionLookCount else {
                    giveUp(completion: completion)
                    return
                }
                try? await Task.sleep(nanoseconds: Self.lookIntervalInNanoseconds)
            } while isInPlace && (presentedViewController.isBeingDismissed || transitionCoordinator != nil)
            end(completion: completion)
        }
    }

    private func giveUp(completion: PresentationHandler) {
        logger.warning("UIKit didn't dismiss \(String(describing: self.presentedViewController), privacy: .public) when the content of its window was replaced.")
        completion()
    }

    // MARK: Its window

    /// Calls `completion` once the window that UIKit has made for the presentation has left the
    /// screen, too: before returning when there is none.
    func waitUntilWindowIsHidden(completion: @escaping PresentationHandler) {
        guard ownWindow?.isHidden == false else {
            completion()
            return
        }
        Task {
            await waitForWindow { $0.isHidden }
            completion()
        }
    }

    /// Returns once the window that UIKit has made for the presentation is gone. It takes the view
    /// of the presented view controller off the screen once more when it is released, soon after the
    /// presentation has ended.
    func waitUntilWindowIsReleased() async {
        await waitForWindow { _ in false }
    }

    private func waitForWindow(orUntil isGone: (UIWindow) -> Bool) async {
        var lookCount = 0
        while lookCount < Self.maximumWindowLookCount, ownWindow.map({ !isGone($0) }) ?? false {
            lookCount += 1
            try? await Task.sleep(nanoseconds: Self.lookIntervalInNanoseconds)
        }
    }
}

#endif
