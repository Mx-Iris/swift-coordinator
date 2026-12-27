import Combine
import UIKit

final class BookListViewController: UICollectionViewController {
    private enum Section {
        case books
    }

    private let viewModel: BookListViewModel
    private var dataSource: UICollectionViewDiffableDataSource<Section, Book>?
    private var booksSubscription: AnyCancellable?

    init(viewModel: BookListViewModel) {
        self.viewModel = viewModel
        super.init(collectionViewLayout: UICollectionViewCompositionalLayout.list(using: .init(appearance: .insetGrouped)))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Library"
        navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .add, primaryAction: UIAction { [viewModel] _ in viewModel.addBook() })

        let cellRegistration = UICollectionView.CellRegistration<UICollectionViewListCell, Book> { cell, _, book in
            var configuration = cell.defaultContentConfiguration()
            configuration.text = book.title
            configuration.secondaryText = book.author
            cell.contentConfiguration = configuration
            cell.accessories = [.disclosureIndicator()]
        }
        let dataSource = UICollectionViewDiffableDataSource<Section, Book>(collectionView: collectionView) { collectionView, indexPath, book in
            collectionView.dequeueConfiguredReusableCell(using: cellRegistration, for: indexPath, item: book)
        }
        self.dataSource = dataSource
        booksSubscription = viewModel.books.sink { [weak self] books in
            var snapshot = NSDiffableDataSourceSnapshot<Section, Book>()
            snapshot.appendSections([.books])
            snapshot.appendItems(books)
            dataSource.apply(snapshot, animatingDifferences: self?.viewIfLoaded?.window != nil)
        }
    }

    override func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        guard let book = dataSource?.itemIdentifier(for: indexPath) else { return }
        viewModel.select(book)
    }
}
