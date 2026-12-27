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
@MainActor
open class SceneCoordinator<Route: Routable, Transition: TransitionProtocol>: Coordinator<Route, Transition>, ScenePresentable
where Transition.Target: UIWindowScene {
    /// The scene the coordinator performs its transitions on.
    public let rootWindowScene: Transition.Target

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
        connectToRootWindowScene()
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
        connectToRootWindowScene()
        performInitialTransition(initialTransition)
    }

    override var transitionTarget: Transition.Target {
        rootWindowScene
    }

    /// ScenePresentable conformance. Returns the type-erased rootWindowScene.
    public var windowScene: UIWindowScene {
        rootWindowScene
    }

    ///
    /// `true` once UIKit has disconnected the scene, whether the user closed it or the system
    /// reclaimed its memory. A scene in the background, or one that is still connecting, stays.
    ///
    open override var isRemovableFromParent: Bool {
        isRootWindowSceneDisconnected
    }

    private func connectToRootWindowScene() {
        precondition(window.windowScene === rootWindowScene, "The window of a scene coordinator must belong to its window scene.")
        rootWindowScene.coordinatorWindow = window
        // Does not retain the coordinator, and ends when that is released.
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleDisconnection(of:)),
            name: UIScene.didDisconnectNotification,
            object: rootWindowScene
        )
    }

    @objc
    private func handleDisconnection(of notification: Notification) {
        isRootWindowSceneDisconnected = true
        rootSceneDidDisconnect()
    }

    ///
    /// Called when UIKit has disconnected the scene, after the scene delegate's
    /// `sceneDidDisconnect(_:)`.
    ///
    /// Removes the children, whose content has gone with the scene, and this coordinator from its
    /// parent, as soon as `isRemovableFromParent` says it can go. A transition in progress that
    /// shows this coordinator keeps it until the transition ends; the parent prunes it then.
    ///
    /// Whatever still retains the coordinator afterwards keeps the window and its content in
    /// memory. Override this method to let go of it, or to save something, and call `super`.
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
