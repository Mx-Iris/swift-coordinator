#if canImport(UIKit)

public import UIKit
import OSLog
import SwiftCoordinator
import CoordinatorSupport

/// Transitions performed on a window scene.
public typealias SceneTransition = Transition<UIWindowScene>

extension Transition.Context where Target: UIWindowScene {
    /// The window scene the transition is performed on.
    public var windowScene: Target { target }

    /// The window the scene's `SceneCoordinator` shows its content in, or the scene's key window
    /// when it has no such coordinator.
    public var window: UIWindow? {
        windowScene.coordinatorWindow ?? windowScene.keyWindow
    }
}

// MARK: - Content of the window

extension Transition where Target: UIWindowScene {
    ///
    /// Makes a presentable the root of the scene's window, and shows the window.
    ///
    /// The window is the one of the scene's `SceneCoordinator`, whichever window is key. As with
    /// `ViewPresentable.setRoot(for:)`, what the previous content presents is dismissed, and the
    /// presentable gets `presented(from:)` with the window: at once, or, when it is itself still
    /// presented, once that presentation has ended. The transition completes after that, once
    /// nothing of the previous content is left on screen, or at once when it presents nothing.
    ///
    /// The scene's coordinator becomes the parent of the presentable's coordinator, also when
    /// that has another one. So a flow that the previous content presents can take over the
    /// window: its coordinator stays, with its own children, when that of the previous content
    /// is removed.
    ///
    public static func show(_ presentable: any ViewPresentable) -> Self {
        Self(
            presentables: [presentable],
            participants: [presentable],
            windowContents: [WindowContent(presentable)],
            animation: nil
        ) { context, completion in
            guard let window = context.window else {
                logger.warning("Couldn't show \(String(describing: presentable), privacy: .public): the scene has no window.")
                completion()
                return
            }
            presentable.setRoot(for: window, completion: completion)
        }
    }

    ///
    /// Presents a presentable from the window's root view controller, or from the topmost view
    /// controller presented above it.
    ///
    /// See `present(_:animation:)` of a view controller's transitions for the parameters, and for
    /// when UIKit refuses. A window without a root view controller logs a warning and completes,
    /// without the presentation callback.
    ///
    public static func present(_ presentable: any ViewPresentable, animation: ViewControllerAnimation? = nil) -> Self {
        performOnRootViewController(.present(presentable, animation: animation))
    }

    ///
    /// Presents a presentable from the window's root view controller itself.
    ///
    /// UIKit refuses this while that is already presenting; use `present(_:animation:)` to
    /// present above what it presents.
    ///
    public static func presentOnRoot(_ presentable: any ViewPresentable, animation: ViewControllerAnimation? = nil) -> Self {
        performOnRootViewController(.presentOnRoot(presentable, animation: animation))
    }

    ///
    /// Dismisses the topmost view controller presented above the window's root view controller.
    /// Completes at once when there is none.
    ///
    /// - Parameter animation:
    ///     Set as the `transitioningDelegate` of the view controller being dismissed. `nil`
    ///     keeps the current delegate, `.default` goes back to UIKit's own animations.
    ///
    public static func dismiss(animation: ViewControllerAnimation? = nil) -> Self {
        performOnRootViewController(.dismiss(animation: animation))
    }

    ///
    /// Dismisses everything presented above the window's root view controller. Completes at once
    /// when there is nothing.
    ///
    /// - Parameter animation:
    ///     Set as the `transitioningDelegate` of the topmost view controller, the only one
    ///     whose dismissal UIKit animates. `nil` keeps the current delegate, `.default` goes
    ///     back to UIKit's own animations.
    ///
    public static func dismissToRoot(animation: ViewControllerAnimation? = nil) -> Self {
        performOnRootViewController(.dismissToRoot(animation: animation))
    }

    /// Like `perform(_:on:)`, with the root view controller the window has by then.
    private static func performOnRootViewController(_ transition: BasicViewTransition) -> Self {
        Self(
            presentables: transition.presentables,
            participants: transition.participants,
            animation: transition.animation
        ) { context, completion in
            guard let rootViewController = context.window?.rootViewController else {
                logger.warning("Couldn't present or dismiss in \(String(describing: context.windowScene), privacy: .public): its window has no root view controller. Show one first.")
                completion()
                return
            }
            transition.perform(on: rootViewController, with: context.options, completion: completion)
        }
    }
}

// MARK: - The scene itself

extension Transition where Target: UIWindowScene {
    ///
    /// Asks the system to close the scene for good, together with its session.
    ///
    /// The transition completes once the system has dealt with the request. The scene
    /// disconnects after that, on an iPad about a second later, and its `SceneCoordinator` leaves
    /// its parent then. iPadOS can keep a scene that is in the background connected for much
    /// longer. Where scenes cannot be closed, for example on an iPhone, this logs a warning and
    /// completes.
    ///
    /// Not available in app extensions, which have no application object to ask.
    ///
    @available(iOSApplicationExtension, unavailable)
    @available(macCatalystApplicationExtension, unavailable)
    @available(tvOSApplicationExtension, unavailable)
    @available(visionOSApplicationExtension, unavailable)
    public static func close() -> Self {
        Self { context, completion in
            SceneRequest.close(context.windowScene, in: .shared, completion: completion)
        }
    }
}

#endif
