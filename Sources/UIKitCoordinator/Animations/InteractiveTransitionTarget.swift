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

    /// The one `animation` had when the transition started.
    private let interactionController: (any PercentDrivenInteractionController)?

    /// Where UIKit's transition coordinator is looked for.
    private let viewControllers: [UIViewController]
    private weak var transitionCoordinator: (any UIViewControllerTransitionCoordinator)?

    init(animation: (any TransitionAnimation)?, viewControllers: [UIViewController]) {
        self.animation = animation
        self.interactionController = animation?.interactionController
        self.viewControllers = viewControllers
    }

    ///
    /// Follows UIKit's transition in progress, if it is not followed already.
    ///
    /// Call it whenever the gesture changes, not only at the start: UIKit's transition can
    /// begin later, after a previous one or as a later step of a `.multiple` chain.
    ///
    func observeTransitionInProgress() {
        // A transition found after this one has ended is another one.
        guard !hasEnded,
              let transitionCoordinator = viewControllers.lazy.compactMap({ $0.transitionCoordinator }).first,
              transitionCoordinator !== self.transitionCoordinator
        else { return }
        self.transitionCoordinator = transitionCoordinator
        transitionCoordinator.notifyWhenInteractionChanges { context in
            self.isCancelled = context.isCancelled
        }
    }

    func cancelInteraction() {
        guard let animation, let interactionController = animation.interactionController, transitionCoordinator?.isInteractive == true else { return }
        interactionController.cancel()
        animation.cleanup()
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
