import UIKit

/// Shows one empty window in the scene the app starts with. Tests add their own windows to it, and
/// decide what is in the scenes they open.
final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    /// Called for the next scene that connects, once, instead of showing an empty window. Returns
    /// the window for the delegate to keep, as the scene delegate of an app does. A test sets it
    /// right before it opens a scene.
    static var connectionHandler: (@MainActor (_ windowScene: UIWindowScene, _ connectionOptions: UIScene.ConnectionOptions) -> UIWindow?)?

    /// The scene the app has started with. Never one that a test has opened.
    private(set) static weak var hostWindowScene: UIWindowScene?

    var window: UIWindow?

    /// The scene coordinator, when a test has the delegate retain it, as that of an app with a single
    /// window does. The library is not part of this target, so its type is not known here.
    var sceneCoordinator: AnyObject?

    func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        guard let windowScene = scene as? UIWindowScene else { return }
        windowScene.sizeRestrictions?.minimumSize = CGSize(width: 480, height: 360)
        windowScene.sizeRestrictions?.maximumSize = CGSize(width: 480, height: 360)
        #if targetEnvironment(macCatalyst)
        // When a collapsed split view controller shows its primary column, AppKit computes a
        // position in the title bar that is not a number, and raises an exception. Without a
        // title there is nothing to lay out.
        windowScene.titlebar?.titleVisibility = .hidden
        #endif

        if let connectionHandler = Self.connectionHandler {
            Self.connectionHandler = nil
            window = connectionHandler(windowScene, connectionOptions)
            return
        }

        let window = UIWindow(windowScene: windowScene)
        window.rootViewController = UIViewController()
        window.makeKeyAndVisible()
        self.window = window
        // The system can also bring back a scene that an earlier run has left open.
        if Self.hostWindowScene == nil {
            Self.hostWindowScene = windowScene
        }
    }
}
