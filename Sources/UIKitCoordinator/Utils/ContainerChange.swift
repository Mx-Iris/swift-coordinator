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
/// What a later change has to do can depend on one that UIKit has put off: which page a pop
/// removes, for example. `performAfterPostponedChanges(in:_:)` waits for those.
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

    /// Those waited for already, by any change. UIKit can still return one right after it has
    /// ended, and never calls a handler added then.
    private static let endedTransitionCoordinators = NSHashTable<AnyObject>.weakObjects()

    private var lookCount = 0

    /// Whether UIKit has put this change off, and it has been neither made nor refused since.
    private var isPostponed = false

    ///
    /// Calls `action`, which looks at the container and then changes it, once the container is
    /// in the state that the changes before lead to.
    ///
    /// That is at once unless UIKit has put one of them off. A change that is in place but still
    /// animating is not waited for. Actions that wait are called in order.
    ///
    static func performAfterPostponedChanges(in containerViewController: UIViewController, _ action: @escaping @MainActor () -> Void) {
        containerViewController.postponedChanges.performAfterwards(action)
    }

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
        let transitionInProgress = transitionCoordinator.flatMap { Self.endedTransitionCoordinators.contains($0) ? nil : $0 }
        if isInPlace() {
            if isAnimated, let transitionInProgress, !otherTransitionCoordinators.contains(transitionInProgress) {
                wait(for: transitionInProgress, then: completion)
            } else {
                completion()
            }
            endPostponement()
        } else if let transitionInProgress {
            beginPostponement()
            wait(for: transitionInProgress) {
                self.follow()
            }
        } else if lookCount < Self.maximumLookCount {
            beginPostponement()
            lookCount += 1
            lookAgainSoon()
        } else {
            logger.warning("UIKit didn't make a change to \(String(describing: self.containerViewController), privacy: .public). It refuses to while the container is being presented, for example.")
            completion()
            endPostponement()
        }
    }

    private func beginPostponement() {
        guard !isPostponed else { return }
        isPostponed = true
        containerViewController.postponedChanges.begin()
    }

    private func endPostponement() {
        guard isPostponed else { return }
        isPostponed = false
        containerViewController.postponedChanges.end()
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
        // Weak, or a transition coordinator that keeps the handler without calling it would never
        // be released, and neither would the handler.
        let fallbackCompletion = FallbackCompletion { [weak transitionCoordinator] in
            Self.endedTransitionCoordinators.add(transitionCoordinator)
            action()
        }
        transitionCoordinator.animate(alongsideTransition: nil) { _ in
            fallbackCompletion.fulfill()
        }
    }
}

/// The changes to one container that UIKit has put off, and what waits for them.
@MainActor
private final class PostponedChanges: NSObject {
    private var count = 0
    private var waitingActions: [@MainActor () -> Void] = []

    func begin() {
        count += 1
    }

    /// Performs what has waited, until UIKit puts off the change that one of the actions makes.
    func end() {
        count -= 1
        while count == 0, !waitingActions.isEmpty {
            waitingActions.removeFirst()()
        }
    }

    func performAfterwards(_ action: @escaping @MainActor () -> Void) {
        guard count > 0 || !waitingActions.isEmpty else {
            action()
            return
        }
        waitingActions.append(action)
    }
}

extension UIViewController {
    nonisolated(unsafe) private static var postponedChangesAssociationKey: UInt8 = 0

    fileprivate var postponedChanges: PostponedChanges {
        if let postponedChanges = objc_getAssociatedObject(self, &Self.postponedChangesAssociationKey) as? PostponedChanges {
            return postponedChanges
        }
        let postponedChanges = PostponedChanges()
        objc_setAssociatedObject(self, &Self.postponedChangesAssociationKey, postponedChanges, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        return postponedChanges
    }
}

#endif
