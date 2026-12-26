#if canImport(UIKit)

import UIKit
import OSLog
import SwiftCoordinator

///
/// Follows a change to a container view controller, such as a push, that UIKit reports no
/// completion for.
///
/// UIKit need not make the change when it is asked to. While a navigation controller performs a
/// transition that cannot be preempted, such as a push with a custom animation, it puts off
/// every change until that has ended, also one without animation. And the transition coordinator
/// found after the change can belong to that earlier transition.
///
/// So the change has ended once it is in place, and, if it is animated, its own transition has
/// ended: the one whose coordinator was not there before. As long as it is not in place, this
/// waits for the transition in progress and looks again. UIKit registers its postponed change
/// with that transition first, so it has been made by then. A change that is not in place
/// although no transition is in progress any more was refused.
///
@MainActor
final class ContainerChange {
    /// How often to look again for a change that is not in place although no transition is in
    /// progress. UIKit also puts changes off until the current transaction is committed, which
    /// has happened after a few turns of the run loop.
    private static let maximumLookCount = 5

    /// Those to look at again, in the order they were made.
    private static var changesToLookAtAgain: [ContainerChange] = []

    private let containerViewController: UIViewController
    private let shownViewController: UIViewController?
    private let isAnimated: Bool
    private let isInPlace: @MainActor () -> Bool
    private let completion: PresentationHandler

    /// Those of transitions that are not the change's own.
    private let otherTransitionCoordinators = NSHashTable<AnyObject>.weakObjects()

    /// Those waited for already. UIKit can still return one right after it has ended, and
    /// never calls a handler added then.
    private let endedTransitionCoordinators = NSHashTable<AnyObject>.weakObjects()

    private var lookCount = 0

    ///
    /// Makes a change and calls `completion` once it has ended, or UIKit has refused it, at once
    /// if there is nothing to wait for.
    ///
    /// - Parameters:
    ///   - containerViewController: The container that changes.
    ///   - shownViewController: What the change shows, if the container may show it in another one
    ///     inside it. A split view controller does.
    ///   - isAnimated: Whether UIKit is asked to animate the change.
    ///   - isInPlace: Whether the change has been made.
    ///   - completion: Called once. Look at the container to know what has become of the change:
    ///     it can have been refused, or cancelled by a gesture.
    ///   - change: Makes the change.
    ///
    static func perform(
        in containerViewController: UIViewController,
        showing shownViewController: UIViewController? = nil,
        isAnimated: Bool,
        isInPlace: @escaping @MainActor () -> Bool,
        completion: @escaping PresentationHandler,
        change: () -> Void
    ) {
        let containerChange = ContainerChange(
            containerViewController: containerViewController,
            shownViewController: shownViewController,
            isAnimated: isAnimated,
            isInPlace: isInPlace,
            completion: completion
        )
        containerChange.recordOtherTransitions()
        change()
        containerChange.follow()
    }

    private init(
        containerViewController: UIViewController,
        shownViewController: UIViewController?,
        isAnimated: Bool,
        isInPlace: @escaping @MainActor () -> Bool,
        completion: @escaping PresentationHandler
    ) {
        self.containerViewController = containerViewController
        self.shownViewController = shownViewController
        self.isAnimated = isAnimated
        self.isInPlace = isInPlace
        self.completion = completion
    }

    private var transitionCoordinator: (any UIViewControllerTransitionCoordinator)? {
        shownViewController?.transitionCoordinator ?? containerViewController.transitionCoordinator
    }

    private func recordOtherTransitions() {
        otherTransitionCoordinators.add(transitionCoordinator)
        guard shownViewController != nil else { return }
        // The container may show the view controller in any of them.
        var remainingViewControllers = [containerViewController]
        while let viewController = remainingViewControllers.popLast() {
            otherTransitionCoordinators.add(viewController.transitionCoordinator)
            remainingViewControllers += viewController.children
        }
    }

    private func follow() {
        let transitionInProgress = transitionCoordinator.flatMap { endedTransitionCoordinators.contains($0) ? nil : $0 }
        if isInPlace() {
            if isAnimated, let transitionInProgress, !otherTransitionCoordinators.contains(transitionInProgress) {
                wait(for: transitionInProgress, then: completion)
            } else {
                completion()
            }
        } else if let transitionInProgress {
            wait(for: transitionInProgress) {
                self.endedTransitionCoordinators.add(transitionInProgress)
                self.follow()
            }
        } else if lookCount < Self.maximumLookCount {
            lookCount += 1
            lookAgainSoon()
        } else {
            logger.warning("UIKit didn't make a change to \(String(describing: self.containerViewController), privacy: .public). It refuses to while the container is being presented, for example.")
            completion()
        }
    }

    /// One timer serves all changes. UIKit can make several postponed ones in the same transition,
    /// and with a timer each they would begin to wait for it, and complete, in any order.
    private func lookAgainSoon() {
        Self.changesToLookAtAgain.append(self)
        guard Self.changesToLookAtAgain.count == 1 else { return }
        Task {
            try? await Task.sleep(nanoseconds: 10_000_000)
            let containerChanges = Self.changesToLookAtAgain
            Self.changesToLookAtAgain = []
            for containerChange in containerChanges {
                containerChange.follow()
            }
        }
    }

    /// Calls `action` once the transition has ended, finished or cancelled, also when UIKit
    /// releases the handler without calling it.
    private func wait(for transitionCoordinator: any UIViewControllerTransitionCoordinator, then action: @escaping PresentationHandler) {
        let fallbackCompletion = FallbackCompletion(action)
        transitionCoordinator.animate(alongsideTransition: nil) { _ in
            fallbackCompletion.fulfill()
        }
    }
}

#endif
