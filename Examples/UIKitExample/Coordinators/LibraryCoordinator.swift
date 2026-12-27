import UIKit
import UIKitCoordinator

/// The library: a list, and a book pushed onto it.
final class LibraryCoordinator: NavigationCoordinator<LibraryRoute> {
    private let session: Session
    private weak var appRouter: (any Router<AppRoute>)?

    init(session: Session, appRouter: (any Router<AppRoute>)?) {
        self.session = session
        self.appRouter = appRouter
        super.init(initialRoute: .list)
    }

    override func prepareTransition(for route: LibraryRoute) -> NavigationTransition {
        switch route {
        case .list:
            return .set([BookListViewController(viewModel: BookListViewModel(session: session, router: self))])
        case .book(let book):
            // The coordinator becomes a child of this one, and leaves again when the user goes back.
            return .push(BookCoordinator(book: book, isInOwnWindow: false, appRouter: appRouter))
        case .newBook:
            let newBookViewController = NewBookViewController(viewModel: NewBookViewModel(session: session, router: self))
            return .present(UINavigationController(rootViewController: newBookViewController))
        case .cancelNewBook:
            return .dismiss()
        case .finishNewBook(let book):
            // The book is pushed once the form has gone.
            return .multiple(.dismiss(), .route(.book(book), on: self))
        }
    }
}
