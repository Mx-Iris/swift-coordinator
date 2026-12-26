#if canImport(UIKit) && !os(tvOS)

package import UIKit

///
/// Stands in for UIKit as the delegate of one of a navigation controller's pop gesture
/// recognizers, so that swiping back performs the animation the application has set.
///
/// UIKit has no API for this. A pop gesture recognizer's delegate is also its target, which
/// always performs UIKit's own animation. For a custom animation the handler takes that
/// target's place; for the others it puts it back. This needs the name of the target's
/// action. Should UIKit rename it, `takeOver()` does nothing, and swiping back performs
/// UIKit's animation, or nothing where UIKit refuses its own gestures.
///
/// It does that in a method of its delegate that is not public, so with this delegate it does
/// not: while the navigation controller's delegate implements the method that provides
/// animations, whatever that returns, and after an interruptible custom animation.
///
/// Seen in UIKit from iOS 18.7 to 27.0, for both of its pop gestures. The conditions UIKit's
/// own delegate applies there, and this one has to replace, are noted where they are used.
///
@MainActor
package final class InteractivePopGestureHandler: NSObject {
    private static let systemAction = Selector(("handleNavigationTransition:"))

    package private(set) weak var gestureRecognizer: UIGestureRecognizer?
    private weak var animationDelegate: NavigationAnimationDelegate?

    /// UIKit's delegate and target. The navigation controller owns it.
    private weak var systemDelegate: (any UIGestureRecognizerDelegate)?

    /// The animation of the pop in progress. `nil` while UIKit's target handles the gesture.
    private var popAnimation: (any TransitionAnimation)?

    /// The pop the gesture has started, until the gesture ends.
    private var interactiveTransition: InteractiveTransition?
    private var hasReplacedSystemTarget = false

    package init(gestureRecognizer: UIGestureRecognizer, animationDelegate: NavigationAnimationDelegate) {
        self.gestureRecognizer = gestureRecognizer
        self.animationDelegate = animationDelegate
        super.init()
    }

    // MARK: Taking over

    /// Becomes the gesture recognizer's delegate, unless the application has set one.
    package func takeOver() {
        guard let gestureRecognizer,
              let currentDelegate = gestureRecognizer.delegate,
              currentDelegate !== self,
              currentDelegate.responds(to: Self.systemAction)
        else { return }
        systemDelegate = currentDelegate
        gestureRecognizer.delegate = self
    }

    /// Leaves the gesture recognizer as UIKit had set it up.
    package func handBack() {
        restoreSystemTarget()
        guard let gestureRecognizer, gestureRecognizer.delegate === self else { return }
        gestureRecognizer.delegate = systemDelegate
    }

    private func replaceSystemTarget() {
        guard !hasReplacedSystemTarget, let gestureRecognizer, let systemDelegate else { return }
        hasReplacedSystemTarget = true
        gestureRecognizer.removeTarget(systemDelegate, action: Self.systemAction)
        gestureRecognizer.addTarget(self, action: #selector(handlePopGesture(_:)))
    }

    private func restoreSystemTarget() {
        popAnimation = nil
        guard hasReplacedSystemTarget, let gestureRecognizer, let systemDelegate else { return }
        hasReplacedSystemTarget = false
        gestureRecognizer.removeTarget(self, action: #selector(handlePopGesture(_:)))
        gestureRecognizer.addTarget(systemDelegate, action: Self.systemAction)
    }

    // MARK: Popping

    /// Performs the pop with `popAnimation`, whose interaction controller follows the gesture.
    @objc
    private func handlePopGesture(_ gestureRecognizer: UIGestureRecognizer) {
        guard let popAnimation, let animationDelegate, let panGestureRecognizer = gestureRecognizer as? UIPanGestureRecognizer else { return }
        let transitionProgress = progress(of: panGestureRecognizer)
        // Before anything that may cancel it.
        interactiveTransition?.observeTransitionInProgress()

        switch panGestureRecognizer.state {
        case .began:
            interactiveTransition = animationDelegate.navigationController.map { startPop(of: $0, with: popAnimation) }
        case .changed:
            interactiveTransition?.updateInteraction(transitionProgress)
        case .ended:
            let velocity = panGestureRecognizer.velocity(in: panGestureRecognizer.view).x * trailingDirection(of: panGestureRecognizer)
            if velocity > animationDelegate.velocityThreshold || transitionProgress > animationDelegate.transitionProgressThreshold {
                interactiveTransition?.finishInteraction()
            } else {
                interactiveTransition?.cancelInteraction()
            }
            interactiveTransition = nil
        case .cancelled, .failed:
            interactiveTransition?.cancelInteraction()
            interactiveTransition = nil
        case .possible:
            break
        @unknown default:
            break
        }
    }

    /// Pops the top view controller, and returns the transition for the gesture to drive. It
    /// takes care of a gesture that ends before UIKit has asked for the interaction controller.
    private func startPop(of navigationController: UINavigationController, with popAnimation: any TransitionAnimation) -> InteractiveTransition {
        popAnimation.start()
        let poppedViewController = navigationController.topViewController
        let interactiveTransition = InteractiveTransition(animation: popAnimation, viewControllers: [navigationController])
        navigationController.changeStackForTransition(
            animated: true,
            isInPlace: { poppedViewController.map { !navigationController.viewControllers.contains($0) } ?? true },
            completion: { interactiveTransition.end() }
        ) { isAnimated in
            _ = navigationController.popViewController(animated: isAnimated)
        }
        interactiveTransition.observeTransitionInProgress()
        return interactiveTransition
    }

    private func progress(of panGestureRecognizer: UIPanGestureRecognizer) -> CGFloat {
        guard let view = panGestureRecognizer.view, view.bounds.width > 0 else { return 0 }
        let translation = panGestureRecognizer.translation(in: view).x * trailingDirection(of: panGestureRecognizer)
        return min(max(translation / view.bounds.width, 0), 1)
    }

    /// 1 when swiping back means moving right, -1 when it means moving left.
    private func trailingDirection(of gestureRecognizer: UIGestureRecognizer) -> CGFloat {
        gestureRecognizer.view?.effectiveUserInterfaceLayoutDirection == .rightToLeft ? -1 : 1
    }
}

// MARK: - UIGestureRecognizerDelegate

extension InteractivePopGestureHandler: UIGestureRecognizerDelegate {
    package func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        // UIKit checks for a transition in progress in the method that this delegate does without;
        // see the class.
        guard let animationDelegate,
              let navigationController = animationDelegate.navigationController,
              navigationController.viewControllers.count > 1,
              navigationController.transitionCoordinator == nil
        else { return false }

        if let popAnimation = animationDelegate.popAnimation {
            // The content gesture recognizes movement in either direction.
            if let panGestureRecognizer = gestureRecognizer as? UIPanGestureRecognizer {
                let velocity = panGestureRecognizer.velocity(in: panGestureRecognizer.view).x
                guard velocity * trailingDirection(of: gestureRecognizer) >= 0 else { return false }
            }
            replaceSystemTarget()
            self.popAnimation = popAnimation
            return true
        }

        restoreSystemTarget()
        guard navigationController.allowsSystemPopGesture,
              systemDelegate?.gestureRecognizerShouldBegin?(gestureRecognizer) ?? true
        else { return false }
        animationDelegate.popGestureWillUseSystemAnimation()
        return true
    }

    package func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        systemDelegate?.gestureRecognizer?(gestureRecognizer, shouldReceive: touch) ?? true
    }

    package func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        systemDelegate?.gestureRecognizer?(gestureRecognizer, shouldRecognizeSimultaneouslyWith: otherGestureRecognizer) ?? false
    }

    package func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRequireFailureOf otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        systemDelegate?.gestureRecognizer?(gestureRecognizer, shouldRequireFailureOf: otherGestureRecognizer) ?? false
    }

    package func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        systemDelegate?.gestureRecognizer?(gestureRecognizer, shouldBeRequiredToFailBy: otherGestureRecognizer) ?? false
    }
}

extension UINavigationController {
    /// Whether the top view controller shows a back button. UIKit's pop gestures only begin
    /// when it does, which it too checks in a method that is not public.
    fileprivate var allowsSystemPopGesture: Bool {
        guard !isNavigationBarHidden, let navigationItem = topViewController?.navigationItem, !navigationItem.hidesBackButton else { return false }
        return navigationItem.leftItemsSupplementBackButton || (navigationItem.leftBarButtonItems ?? []).isEmpty
    }
}

#endif
