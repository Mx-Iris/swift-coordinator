//
//  GestureRecognizerTarget.swift
//  XCoordinator
//
//  Created by Paul Kraft on 19.12.18.
//

#if canImport(UIKit)

import UIKit

///
/// The target of a gesture recognizer that drives interactive transitions.
///
/// The coordinator owns it, and the gesture recognizer references it weakly, as it does every
/// target. So neither keeps the coordinator alive, and once the coordinator is gone the gesture
/// does nothing.
///
@MainActor
final class InteractiveTransitionTarget: NSObject {
    private(set) weak var gestureRecognizer: UIGestureRecognizer?

    /// The transition the gesture has started, until it has ended.
    weak var interactiveTransition: InteractiveTransition?

    private let handler: @MainActor (_ target: InteractiveTransitionTarget, _ gestureRecognizer: UIGestureRecognizer) -> Void

    init(
        gestureRecognizer: UIGestureRecognizer,
        handler: @escaping @MainActor (_ target: InteractiveTransitionTarget, _ gestureRecognizer: UIGestureRecognizer) -> Void
    ) {
        self.gestureRecognizer = gestureRecognizer
        self.handler = handler
        super.init()
        gestureRecognizer.addTarget(self, action: #selector(handleGesture(_:)))
    }

    @objc
    private func handleGesture(_ gestureRecognizer: UIGestureRecognizer) {
        // Before the handler, which may be about to cancel.
        interactiveTransition?.observeTransitionInProgress()
        handler(self, gestureRecognizer)
    }

    /// Stops listening to the gesture recognizer. An interaction in progress is cancelled:
    /// nothing would drive it any more, and UIKit would wait for it forever.
    func remove() {
        gestureRecognizer?.removeTarget(self, action: #selector(handleGesture(_:)))
        interactiveTransition?.cancelInteraction()
    }
}

///
/// A transition a gesture has started. The transition's completion retains it.
///
/// It finds out from UIKit whether the transition was cancelled, because the application may
/// drive the interaction controller itself, and because an interruptible transition can still
/// finish after it was cancelled.
///
@MainActor
final class InteractiveTransition {
    let animation: (any TransitionAnimation)?
    private(set) var isCancelled = false
    private var hasEnded = false

    /// Whether UIKit has begun a transition with the interaction controller. It can begin long
    /// after the gesture: as a later step of a `.multiple` chain, or, for a presentation, once a
    /// dismissal has ended.
    private var hasInteractionBegun = false

    /// The one `animation` had when the transition started.
    private let interactionController: (any PercentDrivenInteractionController)?

    /// Where UIKit's transition coordinator is looked for.
    private let viewControllers: [UIViewController]
    private weak var transitionCoordinator: (any UIViewControllerTransitionCoordinator)?

    /// Those of transitions that were in progress before this one, and may be interactive too.
    private let earlierTransitionCoordinators = NSHashTable<AnyObject>.weakObjects()

    /// Call before the transition is performed.
    init(animation: (any TransitionAnimation)?, viewControllers: [UIViewController]) {
        self.animation = animation
        self.interactionController = animation?.interactionController
        self.viewControllers = viewControllers
        for viewController in viewControllers {
            earlierTransitionCoordinators.add(viewController.transitionCoordinator)
        }
    }

    ///
    /// Follows UIKit's transition in progress, if it is not followed already.
    ///
    /// Call it whenever the gesture changes, not only at the start, because UIKit's transition
    /// can begin later.
    ///
    func observeTransitionInProgress() {
        // A transition found after this one has ended is another one.
        guard !hasEnded,
              let transitionCoordinator = viewControllers.lazy
                  .compactMap({ $0.transitionCoordinator })
                  .first(where: { !self.earlierTransitionCoordinators.contains($0) }),
              transitionCoordinator !== self.transitionCoordinator
        else { return }
        self.transitionCoordinator = transitionCoordinator
        if transitionCoordinator.initiallyInteractive {
            hasInteractionBegun = true
        }
        transitionCoordinator.notifyWhenInteractionChanges { context in
            self.isCancelled = context.isCancelled
        }
    }

    /// Whether the animation still has the interaction controller of this transition.
    ///
    /// It has none any more, or the one of a later transition with the same animation, once this
    /// one has ended or the application has cleaned the animation up.
    private var hasInteractionController: Bool {
        interactionController != nil && animation?.interactionController === interactionController
    }

    /// Moves the transition to `progress`, from 0 to 1.
    func updateInteraction(_ progress: CGFloat) {
        guard hasInteractionController else { return }
        interactionController?.update(progress)
    }

    /// Lets the transition run to its end. One that has not begun yet will not be interactive.
    func finishInteraction() {
        guard hasInteractionController else { return }
        interactionController?.finish()
        animation?.cleanup()
    }

    ///
    /// Takes the transition back, unless the interaction has ended already. One that has not
    /// begun yet is taken back as soon as it begins.
    ///
    func cancelInteraction() {
        guard !hasEnded, hasInteractionController else { return }
        observeTransitionInProgress()
        guard hasInteractionBegun else {
            cancelOnceInteractionBegins()
            return
        }
        guard transitionCoordinator?.isInteractive == true else { return }
        interactionController?.cancel()
        animation?.cleanup()
    }

    ///
    /// Until UIKit has asked for the interaction controller, cancelling that has no effect. And
    /// without it the transition would run to its end, so it stays until then.
    ///
    /// UIKit doesn't tell when a transition begins, so this has to look for it.
    ///
    private func cancelOnceInteractionBegins() {
        Task { [weak self] in
            while true {
                try? await Task.sleep(nanoseconds: 10_000_000)
                guard let self, !hasEnded else { return }
                observeTransitionInProgress()
                if hasInteractionBegun {
                    cancelInteraction()
                    return
                }
            }
        }
    }

    /// Call once the transition has ended, finished or cancelled.
    func end() {
        hasEnded = true
        // An interaction controller left behind would make the next transition with this
        // animation wait for a gesture. With a different one, or none any more, the animation
        // was cleaned up when the gesture ended, and a new gesture may have started it again.
        guard let animation, animation.interactionController === interactionController else { return }
        animation.cleanup()
    }
}

#endif
