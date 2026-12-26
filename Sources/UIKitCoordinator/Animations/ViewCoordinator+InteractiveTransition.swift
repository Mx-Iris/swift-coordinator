//
//  BaseCoordinator.swift
//  XCoordinator
//
//  Created by Paul Kraft on 27.07.18.
//  Copyright © 2018 QuickBird Studios. All rights reserved.
//

#if canImport(UIKit)

public import UIKit
import SwiftCoordinator
import CoordinatorSupport

extension ViewCoordinator {
    ///
    /// Performs `route` when a gesture begins, and lets the gesture drive the transition.
    ///
    /// The route's transition must be created with its animation, and that animation be
    /// interactive, such as an `InteractiveTransitionAnimation`. Otherwise the transition is
    /// performed from start to end. A transition that ends as soon as it starts, such as a push
    /// outside a window or a presentation UIKit refuses, leaves the gesture nothing to drive.
    ///
    /// The route is reported to `completeTransition(for:)` and to `completedRoutes()` as if it
    /// had been triggered, unless the transition is cancelled.
    ///
    /// Cancelling takes back only the step the gesture drives. When that is a step of a
    /// `.multiple` chain, the steps before it are not taken back, and those after it are still
    /// performed.
    ///
    /// The registration lasts until `unregisterInteractiveTransitions(triggeredBy:)`, or as long
    /// as the coordinator and the gesture recognizer exist. It retains the closures, but keeps
    /// neither of the two alive. A closure that uses the coordinator must capture it weakly.
    ///
    /// - Parameters:
    ///   - route: The route to perform.
    ///   - recognizer: The gesture recognizer that drives the transition.
    ///   - progress: Returns the transition's progress, from 0 to 1.
    ///   - shouldFinish: Decides, when the gesture has ended, whether the transition finishes
    ///     or is cancelled. When the system cancels the gesture, the transition is cancelled.
    ///   - completion: Called each time such a transition has ended, finished or cancelled.
    ///
    public func registerInteractiveTransition<GestureRecognizer: UIGestureRecognizer>(
        for route: Route,
        triggeredBy recognizer: GestureRecognizer,
        progress: @escaping @MainActor (GestureRecognizer) -> CGFloat,
        shouldFinish: @escaping @MainActor (GestureRecognizer) -> Bool,
        completion: PresentationHandler? = nil
    ) {
        var interactiveTransition: InteractiveTransition?
        addInteractiveTransitionTarget(
            for: route,
            triggeredBy: recognizer,
            handler: { recognizer, startTransition in
                switch recognizer.state {
                case .began:
                    interactiveTransition = startTransition()
                case .changed:
                    interactiveTransition?.updateInteraction(progress(recognizer))
                case .ended, .cancelled, .failed:
                    if recognizer.state == .ended, shouldFinish(recognizer) {
                        interactiveTransition?.finishInteraction()
                    } else {
                        interactiveTransition?.cancelInteraction()
                    }
                    interactiveTransition = nil
                case .possible:
                    break
                @unknown default:
                    break
                }
            },
            completion: completion
        )
    }

    ///
    /// Calls `handler` whenever a gesture changes, for it to perform `route` and to drive the
    /// transition.
    ///
    /// `registerInteractiveTransition(for:triggeredBy:progress:shouldFinish:completion:)` is
    /// simpler, and enough unless you decide yourself when the transition starts or how the
    /// gesture drives it. See there for what the route's transition needs, when the route is
    /// reported, and how long the registration lasts.
    ///
    /// It also handles a gesture that ends before UIKit begins the transition, which can be a
    /// later step of a `.multiple` chain, or a presentation postponed by a dismissal. Here that
    /// is up to `handler`: until the transition has begun, `finish()` and `cancel()` have no
    /// effect, and nothing drives it afterwards. Calling `cleanup()` on the animation instead
    /// lets the transition run to its end without a gesture.
    ///
    /// - Parameters:
    ///   - route: The route to perform.
    ///   - recognizer: The gesture recognizer that drives the transition.
    ///   - handler: Called with the gesture recognizer and a closure that starts the transition.
    ///     The closure returns the transition's animation, already started: call `update(_:)`
    ///     on its `interactionController` as the gesture moves, and in the end `finish()` or
    ///     `cancel()`. It returns `nil` when the transition has no animation of its own.
    ///   - completion: Called each time such a transition has ended, finished or cancelled.
    ///
    public func registerInteractiveTransition<GestureRecognizer: UIGestureRecognizer>(
        for route: Route,
        triggeredBy recognizer: GestureRecognizer,
        handler: @escaping @MainActor (_ recognizer: GestureRecognizer, _ startTransition: () -> (any TransitionAnimation)?) -> Void,
        completion: PresentationHandler? = nil
    ) {
        addInteractiveTransitionTarget(
            for: route,
            triggeredBy: recognizer,
            handler: { recognizer, startTransition in
                handler(recognizer) { startTransition()?.animation }
            },
            completion: completion
        )
    }

    private func addInteractiveTransitionTarget<GestureRecognizer: UIGestureRecognizer>(
        for route: Route,
        triggeredBy recognizer: GestureRecognizer,
        handler: @escaping @MainActor (_ recognizer: GestureRecognizer, _ startTransition: () -> InteractiveTransition?) -> Void,
        completion: PresentationHandler?
    ) {
        let target = InteractiveTransitionTarget(gestureRecognizer: recognizer) { [weak self] target, recognizer in
            guard let recognizer = recognizer as? GestureRecognizer else { return }
            handler(recognizer) {
                guard let self else { return nil }
                let interactiveTransition = self.startInteractiveTransition(for: route, completion: completion)
                target.interactiveTransition = interactiveTransition
                return interactiveTransition
            }
        }
        interactiveTransitionTargets.removeAll { $0.gestureRecognizer == nil }
        interactiveTransitionTargets.append(target)
    }

    ///
    /// Ends every registration of interactive transitions this coordinator has with
    /// `recognizer`. A transition the gesture is still driving is cancelled.
    ///
    /// Only needed when the gesture should stop working while the coordinator and the gesture
    /// recognizer both live on.
    ///
    public func unregisterInteractiveTransitions(triggeredBy recognizer: UIGestureRecognizer) {
        let removedTargets = interactiveTransitionTargets.filter { $0.gestureRecognizer === recognizer }
        interactiveTransitionTargets.removeAll { $0.gestureRecognizer === recognizer }
        for removedTarget in removedTargets {
            removedTarget.remove()
        }
    }

    /// Like `trigger(_:with:completion:)`, but starts the transition's animation for an
    /// interaction, and does not report the route when the transition was cancelled.
    private func startInteractiveTransition(for route: Route, completion: PresentationHandler?) -> InteractiveTransition {
        let transition = prepareTransition(for: route)
        transition.animation?.start()
        // A transition can take place in one of its participants instead, for example in the
        // coordinator that `.route(_:on:)` hands over to.
        let participantViewControllers = transition.knownParticipants.compactMap { ($0 as? any ViewPresentable)?.viewController }
        let interactiveTransition = InteractiveTransition(
            animation: transition.animation,
            viewControllers: [rootViewController] + participantViewControllers
        )
        // Strong on purpose, see `performTransition(_:with:completion:)`.
        performTransition(transition, with: TransitionOptions(animated: true)) {
            interactiveTransition.end()
            completion?()
            if !interactiveTransition.isCancelled {
                self.finishTransition(for: route)
            }
        }
        interactiveTransition.observeTransitionInProgress()
        return interactiveTransition
    }
}

#endif
