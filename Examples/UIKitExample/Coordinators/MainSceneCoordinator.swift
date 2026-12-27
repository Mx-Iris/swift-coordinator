import UIKit
import UIKitCoordinator

/// Decides what one window shows.
final class MainSceneCoordinator: SceneCoordinator<SceneRoute, SceneTransition> {
    private let session: Session
    private weak var appRouter: (any Router<AppRoute>)?

    init(windowScene: UIWindowScene, session: Session, appRouter: any Router<AppRoute>, initialRoute: SceneRoute) {
        self.session = session
        self.appRouter = appRouter
        // Performs the initial route, so everything `prepareTransition(for:)` uses is set by now.
        super.init(windowScene: windowScene, initialRoute: initialRoute)
    }

    override func prepareTransition(for route: SceneRoute) -> SceneTransition {
        switch route {
        case .welcome:
            let welcomeViewController = WelcomeViewController(viewModel: SignInViewModel(appRouter: appRouter, sceneRouter: self))
            return .multiple(show(welcomeViewController, title: "Library"), removeTabsFromTitlebar())
        case .signInForm:
            let signInViewController = SignInViewController(viewModel: SignInViewModel(appRouter: appRouter, sceneRouter: self))
            return .present(UINavigationController(rootViewController: signInViewController))
        case .cancelSignIn:
            return .dismiss()
        case .library:
            return show(HomeCoordinator(session: session, appRouter: appRouter), title: "Library")
        case .book(let book):
            let bookCoordinator = BookCoordinator(book: book, isInOwnWindow: true, appRouter: appRouter, sceneRouter: self)
            return show(bookCoordinator, title: book.title)
        case .close:
            return .close()
        }
    }

    /// The title is what the app switcher calls the window, and on the Mac it is in the title bar.
    private func show(_ presentable: any ViewPresentable, title: String) -> SceneTransition {
        .multiple(
            .show(presentable),
            .perform { [weak self] in self?.rootWindowScene?.title = title }
        )
    }

    /// On the Mac the tabs are in the title bar, and UIKit leaves them there when something else
    /// replaces the tab bar controller.
    private func removeTabsFromTitlebar() -> SceneTransition {
        #if targetEnvironment(macCatalyst)
        .perform { [weak self] in self?.rootWindowScene?.titlebar?.toolbar = nil }
        #else
        .none()
        #endif
    }
}
