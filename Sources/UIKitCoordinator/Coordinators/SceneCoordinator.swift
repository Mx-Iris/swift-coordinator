#if canImport(UIKit)

public import UIKit
import SwiftCoordinator
import CoordinatorSupport

///
/// A coordinator that manages one window scene and the window with its content.
///
/// Only the system creates scenes, so create the coordinator where it hands one over, in the
/// scene delegate's `scene(_:willConnectTo:options:)`:
///
/// ```swift
/// let sceneCoordinator = LibrarySceneCoordinator(windowScene: windowScene, initialRoute: .library)
/// appCoordinator.addChild(sceneCoordinator)
/// window = sceneCoordinator.window
/// ```
///
/// Something has to retain it: a parent, or the scene delegate. Create only one for each scene:
/// a transition finds the window through the scene, which knows that of the latest coordinator.
///
/// The system also disconnects scenes the user has not closed, to reclaim memory. When it
/// connects such a session again, that is with a new scene, and calls for a new coordinator.
///
/// So once its scene has disconnected, a coordinator is at its end. It lets go of the scene, and
/// what it is asked to do from then on logs a warning and completes without doing anything.
///
@MainActor
open class SceneCoordinator<Route: Routable, Transition: TransitionProtocol>: Coordinator<Route, Transition>, ScenePresentable
where Transition.Target: UIWindowScene {
    ///
    /// The scene the coordinator performs its transitions on, or `nil` once it has disconnected.
    ///
    /// `rootSceneDidDisconnect()` can still read it. After that the coordinator must not retain the
    /// scene: a scene retains its delegate, and the delegate can be what retains the coordinator.
    ///
    public private(set) var rootWindowScene: Transition.Target?

    /// The window the coordinator shows its content in.
    public let window: UIWindow

    /// Whether UIKit has disconnected the scene. The scene's `activationState` does not tell: it
    /// is `.unattached` both then and while the scene is connecting.
    private var isRootWindowSceneDisconnected = false

    ///
    /// Creates a coordinator and triggers `initialRoute`, without animation, before the
    /// initializer returns. With a route that shows something, the window has its content before
    /// it is first drawn.
    ///
    /// - Parameters:
    ///   - windowScene: The scene to manage.
    ///   - window: The window to show content in. Pass one to use a subclass of `UIWindow`, or to
    ///     configure it before it is shown. It must belong to `windowScene`. `nil` creates one.
    ///   - initialRoute: The route to trigger. A window without content cannot present, so let it
    ///     show something.
    ///
    public init(windowScene: Transition.Target, window: UIWindow? = nil, initialRoute: Route?) {
        self.rootWindowScene = windowScene
        self.window = window ?? UIWindow(windowScene: windowScene)
        super.init()
        connect(to: windowScene)
        performInitialRoute(initialRoute)
    }

    ///
    /// Creates a coordinator and performs `initialTransition`, without animation, before the
    /// initializer returns. See `init(windowScene:window:initialRoute:)` for the parameters.
    ///
    public init(windowScene: Transition.Target, window: UIWindow? = nil, initialTransition: Transition?) {
        self.rootWindowScene = windowScene
        self.window = window ?? UIWindow(windowScene: windowScene)
        super.init()
        connect(to: windowScene)
        performInitialTransition(initialTransition)
    }

    override var transitionTarget: Transition.Target? {
        rootWindowScene
    }

    /// ScenePresentable conformance. Returns the type-erased rootWindowScene, `nil` once it has
    /// disconnected.
    public var windowScene: UIWindowScene? {
        rootWindowScene
    }

    ///
    /// `true` once UIKit has disconnected the scene, whether the user closed it or the system
    /// reclaimed its memory. A scene in the background, or one that is still connecting, stays.
    ///
    open override var isRemovableFromParent: Bool {
        isRootWindowSceneDisconnected
    }

    private func connect(to windowScene: Transition.Target) {
        precondition(window.windowScene === windowScene, "The window of a scene coordinator must belong to its window scene.")
        windowScene.coordinatorWindow = window
        // Does not retain the coordinator, and ends when that is released.
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleDisconnection(of:)),
            name: UIScene.didDisconnectNotification,
            object: windowScene
        )
    }

    @objc
    private func handleDisconnection(of notification: Notification) {
        // The observer does not retain the scene. A later one could get its address, and disconnect.
        guard !isRootWindowSceneDisconnected else { return }
        isRootWindowSceneDisconnected = true
        rootSceneDidDisconnect()
        // Not before, so that an override can still read it.
        rootWindowScene = nil
    }

    ///
    /// Called when UIKit has disconnected the scene, after the scene delegate's
    /// `sceneDidDisconnect(_:)`. `rootWindowScene` is still there, and becomes `nil` when this
    /// method has returned.
    ///
    /// Removes the children, whose content has gone with the scene, and this coordinator from its
    /// parent, as soon as `isRemovableFromParent` says it can go. A transition in progress that
    /// shows this coordinator keeps it until the transition ends; the parent prunes it then.
    ///
    /// Whatever still retains the coordinator afterwards keeps the window and its content in
    /// memory. The scene delegate may: the system releases it together with the scene. Override
    /// this method to let go of the coordinator elsewhere, or to save something, and call `super`.
    ///
    open func rootSceneDidDisconnect() {
        // Not only those that can be pruned: UIKit leaves the content in the window.
        removeAllChildren()
        if parent != nil, !isHeld, isRemovableFromParent {
            removeFromParent()
        }
    }
}

#endif
