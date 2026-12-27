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
            return .show(WelcomeViewController(viewModel: SignInViewModel(appRouter: appRouter, sceneRouter: self)))
        case .signInForm:
            let signInViewController = SignInViewController(viewModel: SignInViewModel(appRouter: appRouter, sceneRouter: self))
            return .present(UINavigationController(rootViewController: signInViewController))
        case .cancelSignIn:
            return .dismiss()
        case .library:
            return .show(HomeCoordinator(session: session, appRouter: appRouter))
        case .book(let book):
            return .show(BookCoordinator(book: book, isInOwnWindow: true, appRouter: appRouter, sceneRouter: self))
        case .close:
            return .close()
        }
    }
}
