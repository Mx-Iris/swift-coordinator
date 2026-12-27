import Foundation

struct Book: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let author: String
    var year: Int?
    var synopsis = "No synopsis yet."
}

extension Book {
    static let samples = [
        Book(
            id: "frankenstein",
            title: "Frankenstein",
            author: "Mary Shelley",
            year: 1818,
            synopsis: "A young scientist brings a creature to life, abandons it, and learns what it means to have made something that can suffer."
        ),
        Book(
            id: "jane-eyre",
            title: "Jane Eyre",
            author: "Charlotte Brontë",
            year: 1847,
            synopsis: "A governess with firm principles falls in love with her employer, whose house keeps a secret on the third floor."
        ),
        Book(
            id: "moby-dick",
            title: "Moby-Dick",
            author: "Herman Melville",
            year: 1851,
            synopsis: "Ishmael goes to sea on a whaler, whose captain wants only one whale and does not care what that costs."
        ),
        Book(
            id: "middlemarch",
            title: "Middlemarch",
            author: "George Eliot",
            year: 1871,
            synopsis: "The people of a provincial town marry, scheme and compromise while reform and the railway close in on them."
        ),
        Book(
            id: "time-machine",
            title: "The Time Machine",
            author: "H. G. Wells",
            year: 1895,
            synopsis: "An inventor travels to the year 802,701 and finds that humanity has become two species, one of which eats the other."
        ),
    ]
}
