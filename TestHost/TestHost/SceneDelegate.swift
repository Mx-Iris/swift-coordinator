import UIKit

/// Shows one empty window. Tests add their own windows to the same scene.
final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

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

        let window = UIWindow(windowScene: windowScene)
        window.rootViewController = UIViewController()
        window.makeKeyAndVisible()
        self.window = window
    }
}
