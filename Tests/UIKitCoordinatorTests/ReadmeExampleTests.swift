#if canImport(UIKit)

import Testing

// The "Getting started › UIKit" examples of README.md, one after the other. Keep the two the same.

// README example begins
import UIKit
import UIKitCoordinator

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene,
              let appDelegate = UIApplication.shared.delegate as? AppDelegate else { return }
        let sceneCoordinator = LibrarySceneCoordinator(windowScene: windowScene, initialRoute: .library)
        appDelegate.appCoordinator.addChild(sceneCoordinator)
        window = sceneCoordinator.window
    }
}

enum SceneRoute: Routable {
    case library
    case close
}

final class LibrarySceneCoordinator: SceneCoordinator<SceneRoute, SceneTransition> {
    override func prepareTransition(for route: SceneRoute) -> SceneTransition {
        switch route {
        case .library:
            return .show(LibraryCoordinator())
        case .close:
            return .close()
        }
    }
}

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    let appCoordinator = LibraryAppCoordinator()
}

enum AppRoute: Routable {
    case newWindow
}

final class LibraryAppCoordinator: AppCoordinator<AppRoute> {
    override func prepareTransition(for route: AppRoute) -> AppTransition {
        switch route {
        case .newWindow:
            return .openScene()
        }
    }
}
// README example ends

// README example begins
enum LibraryRoute: Routable {
    case list
    case detail(title: String)
    case settings
    case closeSettings
}

final class LibraryCoordinator: NavigationCoordinator<LibraryRoute> {
    init() {
        super.init(initialRoute: .list)
    }

    override func prepareTransition(for route: LibraryRoute) -> NavigationTransition {
        switch route {
        case .list:
            let listViewController = LibraryViewController()
            listViewController.router = self
            return .set([listViewController])
        case .detail(let title):
            let detailViewController = UIViewController()
            detailViewController.title = title
            return .push(detailViewController)
        case .settings:
            let settingsViewController = SettingsViewController()
            settingsViewController.router = self
            return .present(UINavigationController(rootViewController: settingsViewController))
        case .closeSettings:
            return .dismiss()
        }
    }
}

final class LibraryViewController: UIViewController {
    weak var router: (any Router<LibraryRoute>)?

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Settings", primaryAction: UIAction { [weak self] _ in
            self?.router?.trigger(.settings)
        })
    }
}

final class SettingsViewController: UIViewController {
    weak var router: (any Router<LibraryRoute>)?

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .done, primaryAction: UIAction { [weak self] _ in
            self?.router?.trigger(.closeSettings)
        })
    }
}
// README example ends

/// A name space, because the app with a single window has a `SceneDelegate` too.
private enum SingleWindowExample {
    // README example begins
    final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
        var window: UIWindow?
        private var sceneCoordinator: LibrarySceneCoordinator?

        func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
            guard let windowScene = scene as? UIWindowScene else { return }
            let sceneCoordinator = LibrarySceneCoordinator(windowScene: windowScene, initialRoute: .library)
            self.sceneCoordinator = sceneCoordinator
            window = sceneCoordinator.window
        }
    }
    // README example ends
}

// Only UIKit creates scenes, and there is no application here, so the delegates and the
// coordinators of the scene and the application are only compiled.

@MainActor
@Suite("README example")
struct ReadmeExampleTests {
    @Test("the example shows its initial route and pushes a detail page")
    func exampleNavigates() throws {
        let coordinator = LibraryCoordinator()
        let listViewController = try #require(coordinator.rootViewController.topViewController as? LibraryViewController)
        // Compared outside the macro: it would use `any Router<LibraryRoute>` as a generic
        // argument, which needs iOS 16.
        let isRoutedByCoordinator = listViewController.router === coordinator
        #expect(isRoutedByCoordinator)

        listViewController.router?.trigger(.detail(title: "Swift"))

        #expect(coordinator.rootViewController.viewControllers.count == 2)
        #expect(coordinator.rootViewController.topViewController?.title == "Swift")
    }
}

#endif
