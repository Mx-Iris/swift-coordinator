import Combine
import Foundation

/// What all windows of the app share.
@MainActor
final class Session {
    /// Set by the app coordinator, which then changes what every window shows.
    var isSignedIn = false

    @Published private(set) var books = Book.samples

    func book(withIdentifier identifier: Book.ID) -> Book? {
        books.first { $0.id == identifier }
    }

    func addBook(title: String, author: String) -> Book {
        let book = Book(id: UUID().uuidString, title: title, author: author)
        books.append(book)
        return book
    }
}
