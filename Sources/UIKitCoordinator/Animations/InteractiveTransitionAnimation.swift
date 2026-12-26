//
//  InteractiveTransitionAnimation.swift
//  XCoordinator
//
//  Created by Joan Disho on 03.05.18.
//  Copyright © 2018 QuickBird Studios. All rights reserved.
//

#if canImport(UIKit)

public import UIKit

///
/// An animation whose progress a gesture can drive.
///
/// It is interactive between `start()` and `cleanup()`, which an interactive transition calls;
/// see `ViewCoordinator.registerInteractiveTransition(for:triggeredBy:progress:shouldFinish:completion:)`.
/// In any other transition it runs from start to end, like a `StaticTransitionAnimation`.
///
@MainActor
open class InteractiveTransitionAnimation: NSObject, TransitionAnimation {
    private let duration: TimeInterval
    private let performAnimation: @MainActor (_ context: any UIViewControllerContextTransitioning) -> Void
    private let interactionControllerProvider: @MainActor () -> (any PercentDrivenInteractionController)?

    public private(set) var interactionController: (any PercentDrivenInteractionController)?

    ///
    /// - Parameters:
    ///   - duration: The duration of the animation, in seconds, when nothing drives it.
    ///   - performAnimation: Adds the destination view to the context's container view and
    ///     animates it. Must call `completeTransition(_:)` on the context when the animation
    ///     has ended, with `false` when `transitionWasCancelled` is `true`.
    ///   - makeInteractionController: Creates the interaction controller, once for each
    ///     interactive transition. A `UIPercentDrivenInteractiveTransition` by default, which
    ///     needs `performAnimation` to use UIView animations.
    ///
    public init(
        duration: TimeInterval,
        performAnimation: @escaping @MainActor (_ context: any UIViewControllerContextTransitioning) -> Void,
        makeInteractionController: @escaping @MainActor () -> (any PercentDrivenInteractionController)? = { UIPercentDrivenInteractiveTransition() }
    ) {
        self.duration = duration
        self.performAnimation = performAnimation
        self.interactionControllerProvider = makeInteractionController
        super.init()
    }

    ///
    /// Creates an interactive animation that looks like `animation`, whose animation code must
    /// meet the requirements of `init(duration:performAnimation:makeInteractionController:)`.
    ///
    public convenience init(
        _ animation: StaticTransitionAnimation,
        makeInteractionController: @escaping @MainActor () -> (any PercentDrivenInteractionController)? = { UIPercentDrivenInteractiveTransition() }
    ) {
        self.init(
            duration: animation.transitionDuration(using: nil),
            performAnimation: { context in animation.animateTransition(using: context) },
            makeInteractionController: makeInteractionController
        )
    }

    open func transitionDuration(using transitionContext: (any UIViewControllerContextTransitioning)?) -> TimeInterval {
        duration
    }

    open func animateTransition(using transitionContext: any UIViewControllerContextTransitioning) {
        performAnimation(transitionContext)
    }

    /// Creates the interaction controller of an interactive transition that is about to start,
    /// by default with the closure given to the initializer. With `nil`, the transition is not
    /// interactive.
    open func makeInteractionController() -> (any PercentDrivenInteractionController)? {
        interactionControllerProvider()
    }

    open func start() {
        interactionController = makeInteractionController()
    }

    open func cleanup() {
        interactionController = nil
    }
}

#endif
