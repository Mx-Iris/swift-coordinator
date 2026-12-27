import SwiftCoordinator

// Where the user can go, the same on both platforms. How it looks there is up to the coordinators.

/// Handled by the coordinator of the application, which knows every window.
enum AppRoute: Routable {
    case newWindow
    case bookWindow(Book)
    case signIn
    case signOut
}

/// Handled by the coordinator of one window.
enum SceneRoute: Routable {
    case welcome
    case signInForm
    case cancelSignIn
    case library
    case book(Book)
    case close
}

/// Handled inside a window that shows the library.
enum LibraryRoute: Routable {
    case list
    case book(Book)
    case newBook
    case cancelNewBook
    case finishNewBook(Book)
}

/// Handled by the coordinator of one book, in the library as well as in a window of its own.
enum BookRoute: Routable {
    case facts
    case openInNewWindow
    case closeWindow
}
