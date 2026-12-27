import AppKit
import AppKitCoordinator

/// Opens windows, and changes what all of them show at once.
final class ExampleAppCoordinator: AppCoordinator<AppRoute> {
    private let session = Session()

    /// The windows on screen. A scene coordinator leaves its parent when its window closes.
    private var sceneCoordinators: [MainSceneCoordinator] {
        children.compactMap { $0 as? MainSceneCoordinator }
    }

    override func prepareTransition(for route: AppRoute) -> AppTransition {
        switch route {
        case .newWindow:
            .show(makeSceneCoordinator(initialRoute: session.isSignedIn ? .library : .welcome))
        case .bookWindow(let book):
            .show(makeSceneCoordinator(initialRoute: .book(book)))
        case .signIn:
            showInEveryWindow(.library, isSignedIn: true)
        case .signOut:
            showInEveryWindow(.welcome, isSignedIn: false)
        }
    }

    private func makeSceneCoordinator(initialRoute: SceneRoute) -> MainSceneCoordinator {
        MainSceneCoordinator(session: session, appRouter: self, initialRoute: initialRoute)
    }

    private func showInEveryWindow(_ route: SceneRoute, isSignedIn: Bool) -> AppTransition {
        .multiple(
            .perform { [session] in session.isSignedIn = isSignedIn },
            .multiple(sceneCoordinators.map { .trigger(route, on: $0) })
        )
    }

    // MARK: Menu actions

    @objc func newWindow(_ sender: Any?) {
        trigger(.newWindow)
    }

    @objc func signOut(_ sender: Any?) {
        trigger(.signOut)
    }

    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        if item.action == #selector(signOut(_:)) {
            return session.isSignedIn
        }
        return super.validateUserInterfaceItem(item)
    }
}
