import AppKit

final class BookViewController: NSViewController {
    /// Set by the coordinator, which is the router of the view model.
    var viewModel: BookViewModel?

    /// Where the popover with the facts points to.
    private(set) lazy var factsButton = NSButton(title: "Facts", target: self, action: #selector(showFacts))

    override func loadView() {
        view = NSView()
        guard let viewModel else { return }

        let titleLabel = NSTextField(wrappingLabelWithString: viewModel.book.title)
        titleLabel.font = .preferredFont(forTextStyle: .largeTitle)
        let authorLabel = NSTextField(wrappingLabelWithString: viewModel.book.author)
        authorLabel.font = .preferredFont(forTextStyle: .headline)
        authorLabel.textColor = .secondaryLabelColor
        let synopsisLabel = NSTextField(wrappingLabelWithString: viewModel.book.synopsis)
        synopsisLabel.font = .preferredFont(forTextStyle: .body)

        let windowButton = viewModel.isInOwnWindow
            ? NSButton(title: "Close Window", target: self, action: #selector(closeWindow))
            : NSButton(title: "Open in New Window", target: self, action: #selector(openInNewWindow))
        let buttons = NSStackView(views: [factsButton, windowButton])

        let stackView = NSStackView(views: [titleLabel, authorLabel, synopsisLabel, buttons])
        stackView.orientation = .vertical
        stackView.alignment = .leading
        stackView.spacing = 12
        stackView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stackView)
        NSLayoutConstraint.activate([
            stackView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 24),
            stackView.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 24),
            stackView.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -24),
        ])
    }

    @objc private func showFacts() {
        viewModel?.showFacts()
    }

    @objc private func openInNewWindow() {
        viewModel?.openInNewWindow()
    }

    @objc private func closeWindow() {
        viewModel?.closeWindow()
    }
}

/// Holds the book next to the list. The library's coordinator embeds one book after another in it.
final class BookContainerViewController: NSViewController {
    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 560, height: 500))
    }
}

/// What is next to the list before a book is selected.
final class NoBookViewController: NSViewController {
    override func loadView() {
        view = NSView()
        let label = NSTextField(labelWithString: "No Book Selected")
        label.font = .preferredFont(forTextStyle: .title2)
        label.textColor = .tertiaryLabelColor
        label.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: view.safeAreaLayoutGuide.centerXAnchor),
            label.centerYAnchor.constraint(equalTo: view.safeAreaLayoutGuide.centerYAnchor),
        ])
    }
}
