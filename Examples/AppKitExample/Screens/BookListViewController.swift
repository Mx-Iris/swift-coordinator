import AppKit
import Combine

final class BookListViewController: NSViewController, NSTableViewDelegate {
    private enum Section {
        case books
    }

    private let viewModel: BookListViewModel
    private let tableView = NSTableView()
    private var dataSource: NSTableViewDiffableDataSource<Section, Book>?
    private var booksSubscription: AnyCancellable?

    init(viewModel: BookListViewModel) {
        self.viewModel = viewModel
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func loadView() {
        tableView.addTableColumn(NSTableColumn(identifier: NSUserInterfaceItemIdentifier("Book")))
        tableView.headerView = nil
        tableView.style = .sourceList
        tableView.rowSizeStyle = .custom
        tableView.rowHeight = 44
        let scrollView = NSScrollView()
        scrollView.documentView = tableView
        scrollView.hasVerticalScroller = true
        scrollView.drawsBackground = false
        view = scrollView
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        let dataSource = NSTableViewDiffableDataSource<Section, Book>(tableView: tableView) { tableView, _, _, book in
            let cellView = tableView.makeView(withIdentifier: BookTableCellView.reuseIdentifier, owner: nil) as? BookTableCellView ?? BookTableCellView()
            cellView.configure(with: book)
            return cellView
        }
        self.dataSource = dataSource
        tableView.delegate = self
        booksSubscription = viewModel.books.sink { [weak self] books in
            var snapshot = NSDiffableDataSourceSnapshot<Section, Book>()
            snapshot.appendSections([.books])
            snapshot.appendItems(books)
            dataSource.apply(snapshot, animatingDifferences: self?.view.window != nil)
        }
    }

    func select(_ book: Book) {
        guard let row = dataSource?.row(forItemIdentifier: book) else { return }
        tableView.selectRowIndexes([row], byExtendingSelection: false)
        tableView.scrollRowToVisible(row)
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard let book = dataSource?.itemIdentifier(forRow: tableView.selectedRow) else { return }
        viewModel.select(book)
    }
}

private final class BookTableCellView: NSTableCellView {
    static let reuseIdentifier = NSUserInterfaceItemIdentifier("BookTableCellView")

    private let titleLabel = NSTextField(labelWithString: "")
    private let authorLabel = NSTextField(labelWithString: "")

    init() {
        super.init(frame: .zero)
        identifier = Self.reuseIdentifier
        authorLabel.font = .preferredFont(forTextStyle: .subheadline)
        authorLabel.textColor = .secondaryLabelColor
        for label in [titleLabel, authorLabel] {
            label.lineBreakMode = .byTruncatingTail
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }
        let stackView = NSStackView(views: [titleLabel, authorLabel])
        stackView.orientation = .vertical
        stackView.alignment = .leading
        stackView.spacing = 2
        stackView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stackView)
        NSLayoutConstraint.activate([
            stackView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            stackView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            stackView.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(with book: Book) {
        titleLabel.stringValue = book.title
        authorLabel.stringValue = book.author
    }
}
