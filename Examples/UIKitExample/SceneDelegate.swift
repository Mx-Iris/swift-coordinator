import UIKit

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    /// Only the system creates scenes. This is where each one gets its coordinator, which makes the
    /// window and fills it before it is first drawn.
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene,
              let appDelegate = UIApplication.shared.delegate as? AppDelegate else { return }
        let sceneCoordinator = appDelegate.appCoordinator.addSceneCoordinator(
            for: windowScene,
            userActivities: connectionOptions.userActivities
        )
        window = sceneCoordinator.window
    }
}
