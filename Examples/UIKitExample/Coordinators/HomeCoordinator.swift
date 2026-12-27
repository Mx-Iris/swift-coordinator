import UIKit
import UIKitCoordinator

enum HomeRoute: Routable {
    case library
    case settings
    case newWindow
    case signOut
}

/// The tabs of a window that is signed in. Each tab has a coordinator, or just a view controller.
final class HomeCoordinator: TabBarCoordinator<HomeRoute> {
    private weak var appRouter: (any Router<AppRoute>)?

    init(session: Session, appRouter: (any Router<AppRoute>)?) {
        self.appRouter = appRouter
        let libraryCoordinator = LibraryCoordinator(session: session, appRouter: appRouter)
        libraryCoordinator.rootViewController.tabBarItem = UITabBarItem(title: "Library", image: UIImage(systemName: "books.vertical"), tag: 0)
        let settingsViewController = SettingsViewController()
        let settingsNavigationController = UINavigationController(rootViewController: settingsViewController)
        settingsNavigationController.tabBarItem = UITabBarItem(title: "Settings", image: UIImage(systemName: "gearshape"), tag: 1)
        super.init(tabs: [libraryCoordinator, settingsNavigationController])
        settingsViewController.router = self
    }

    override func prepareTransition(for route: HomeRoute) -> TabBarTransition {
        switch route {
        case .library:
            .selectItem(at: 0)
        case .settings:
            .selectItem(at: 1)
        case .newWindow:
            handOver(.newWindow)
        case .signOut:
            handOver(.signOut)
        }
    }

    private func handOver(_ route: AppRoute) -> TabBarTransition {
        appRouter.map { .trigger(route, on: $0) } ?? .none()
    }
}
