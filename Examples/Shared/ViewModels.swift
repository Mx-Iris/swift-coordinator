import Combine
import SwiftCoordinator

// The view models import neither AppKit nor UIKit. They hold their router weakly: a coordinator owns
// the view controllers it shows, and those own their view models.

@MainActor
final class SignInViewModel {
    private weak var appRouter: (any Router<AppRoute>)?
    private weak var sceneRouter: (any Router<SceneRoute>)?

    init(appRouter: (any Router<AppRoute>)?, sceneRouter: any Router<SceneRoute>) {
        self.appRouter = appRouter
        self.sceneRouter = sceneRouter
    }

    func openForm() {
        sceneRouter?.trigger(.signInForm)
    }

    func cancel() {
        sceneRouter?.trigger(.cancelSignIn)
    }

    /// Nothing closes the form: the library replaces the content of the window, and what that
    /// presents goes with it.
    func signIn() {
        appRouter?.trigger(.signIn)
    }
}

@MainActor
final class BookListViewModel {
    private let session: Session
    private weak var router: (any Router<LibraryRoute>)?

    var books: some Publisher<[Book], Never> {
        session.$books
    }

    init(session: Session, router: any Router<LibraryRoute>) {
        self.session = session
        self.router = router
    }

    func select(_ book: Book) {
        router?.trigger(.book(book))
    }

    func addBook() {
        router?.trigger(.newBook)
    }
}

@MainActor
final class NewBookViewModel {
    var title = ""
    var author = ""

    private let session: Session
    private weak var router: (any Router<LibraryRoute>)?

    var canSave: Bool {
        !title.isEmpty && !author.isEmpty
    }

    init(session: Session, router: any Router<LibraryRoute>) {
        self.session = session
        self.router = router
    }

    func save() {
        guard canSave else { return }
        router?.trigger(.finishNewBook(session.addBook(title: title, author: author)))
    }

    func cancel() {
        router?.trigger(.cancelNewBook)
    }
}

@MainActor
final class BookViewModel {
    let book: Book
    let isInOwnWindow: Bool
    private weak var router: (any Router<BookRoute>)?

    var facts: [(name: String, value: String)] {
        [
            ("Author", book.author),
            ("First published", book.year.map { String($0) } ?? "Unknown"),
        ]
    }

    init(book: Book, isInOwnWindow: Bool, router: any Router<BookRoute>) {
        self.book = book
        self.isInOwnWindow = isInOwnWindow
        self.router = router
    }

    func showFacts() {
        router?.trigger(.facts)
    }

    func openInNewWindow() {
        router?.trigger(.openInNewWindow)
    }

    func closeWindow() {
        router?.trigger(.closeWindow)
    }
}
