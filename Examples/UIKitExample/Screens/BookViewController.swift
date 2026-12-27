import UIKit

final class BookViewController: UIViewController {
    /// Set by the coordinator, which is the router of the view model.
    var viewModel: BookViewModel?

    /// Where the popover with the facts points to.
    let factsButton = UIButton(configuration: .bordered())

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        navigationItem.largeTitleDisplayMode = .never
        guard let viewModel else { return }

        let titleLabel = UILabel()
        titleLabel.text = viewModel.book.title
        titleLabel.font = .preferredFont(forTextStyle: .largeTitle)
        let authorLabel = UILabel()
        authorLabel.text = viewModel.book.author
        authorLabel.font = .preferredFont(forTextStyle: .headline)
        authorLabel.textColor = .secondaryLabel
        let synopsisLabel = UILabel()
        synopsisLabel.text = viewModel.book.synopsis
        synopsisLabel.font = .preferredFont(forTextStyle: .body)
        for label in [titleLabel, authorLabel, synopsisLabel] {
            label.numberOfLines = 0
            label.adjustsFontForContentSizeCategory = true
        }

        factsButton.configuration?.title = "Facts"
        factsButton.addAction(UIAction { _ in viewModel.showFacts() }, for: .primaryActionTriggered)
        let buttons = UIStackView(arrangedSubviews: [factsButton] + windowButtons(for: viewModel))
        buttons.spacing = 12

        view.addForm([titleLabel, authorLabel, synopsisLabel, buttons], alignment: .leading)
    }

    /// Not on an iPhone, where an app has one window.
    private func windowButtons(for viewModel: BookViewModel) -> [UIButton] {
        guard UIApplication.shared.supportsMultipleScenes else { return [] }
        let action = viewModel.isInOwnWindow
            ? UIAction(title: "Close Window") { _ in viewModel.closeWindow() }
            : UIAction(title: "Open in New Window") { _ in viewModel.openInNewWindow() }
        return [UIButton(configuration: .bordered(), primaryAction: action)]
    }
}
