#if canImport(UIKit)

import Testing

// The "Getting started › UIKit" example of README.md. Keep the two the same.

// README example begins
import UIKit
import UIKitCoordinator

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
