import AppKit
import AppKitCoordinator

/// The library: a list in the sidebar, and the selected book next to it.
final class LibraryCoordinator: ViewCoordinator<LibraryRoute, ViewTransition<NSSplitViewController>> {
    private let session: Session
    private weak var appRouter: (any Router<AppRoute>)?
    private weak var bookListViewController: BookListViewController?
    private let bookContainerViewController = BookContainerViewController()

    init(session: Session, appRouter: (any Router<AppRoute>)?) {
        self.session = session
        self.appRouter = appRouter
        super.init(rootViewController: NSSplitViewController(), initialRoute: .list)
    }

    override func prepareTransition(for route: LibraryRoute) -> ViewTransition<NSSplitViewController> {
        switch route {
        case .list:
            let bookListViewController = BookListViewController(viewModel: BookListViewModel(session: session, router: self))
            self.bookListViewController = bookListViewController
            return .multiple(
                .insert(bookListViewController, kind: .sidebar, at: 0),
                .perform { [rootViewController] in rootViewController.splitViewItems.first?.minimumThickness = 200 },
                .insert(bookContainerViewController, at: 1),
                .embed(NoBookViewController(), in: bookContainerViewController)
            )
        case .book(let book):
            // The coordinator becomes a child of this one, and leaves again when another book takes
            // its place.
            return .transition(
                to: BookCoordinator(book: book, isInOwnWindow: false, appRouter: appRouter),
                in: bookContainerViewController,
                options: .crossfade
            )
        case .newBook:
            return .present(NewBookViewController(viewModel: NewBookViewModel(session: session, router: self)), mode: .sheet)
        case .cancelNewBook:
            return .dismiss()
        case .finishNewBook(let book):
            // Selecting the book in the list triggers the route that shows it.
            return .multiple(
                .dismiss(),
                .perform { [weak self] in self?.bookListViewController?.select(book) }
            )
        }
    }

    // MARK: Menu and toolbar actions

    @objc func newBook(_ sender: Any?) {
        trigger(.newBook)
    }
}
