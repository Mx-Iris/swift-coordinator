import AppKit
import AppKitCoordinator

typealias BookTransition = Transition<BookViewController>

/// One book, next to the list of the library or alone in a window.
final class BookCoordinator: ViewCoordinator<BookRoute, BookTransition> {
    private let book: Book
    private weak var appRouter: (any Router<AppRoute>)?
    private weak var sceneRouter: (any Router<SceneRoute>)?

    init(book: Book, isInOwnWindow: Bool, appRouter: (any Router<AppRoute>)?, sceneRouter: (any Router<SceneRoute>)? = nil) {
        self.book = book
        self.appRouter = appRouter
        self.sceneRouter = sceneRouter
        let bookViewController = BookViewController()
        super.init(rootViewController: bookViewController, initialRoute: nil)
        bookViewController.viewModel = BookViewModel(book: book, isInOwnWindow: isInOwnWindow, router: self)
    }

    override func prepareTransition(for route: BookRoute) -> BookTransition {
        switch route {
        case .facts:
            guard let viewModel = rootViewController.viewModel else { return .none() }
            let factsButton = rootViewController.factsButton
            return .present(
                FactsViewController(facts: viewModel.facts),
                mode: .popover(relativeTo: factsButton.bounds, of: factsButton, preferredEdge: .maxY)
            )
        case .openInNewWindow:
            return appRouter.map { .trigger(.bookWindow(book), on: $0) } ?? .none()
        case .closeWindow:
            return sceneRouter.map { .trigger(.close, on: $0) } ?? .none()
        }
    }
}
