import AppKit

final class FactsViewController: NSViewController {
    private let facts: [(name: String, value: String)]

    init(facts: [(name: String, value: String)]) {
        self.facts = facts
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func loadView() {
        let gridView = NSGridView(views: facts.map { fact in
            let nameLabel = NSTextField(labelWithString: fact.name)
            nameLabel.textColor = .secondaryLabelColor
            return [nameLabel, NSTextField(labelWithString: fact.value)]
        })
        gridView.rowAlignment = .firstBaseline
        gridView.column(at: 0).xPlacement = .trailing
        gridView.translatesAutoresizingMaskIntoConstraints = false
        view = NSView()
        view.addSubview(gridView)
        NSLayoutConstraint.activate([
            gridView.topAnchor.constraint(equalTo: view.topAnchor, constant: 16),
            gridView.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            gridView.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            gridView.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -16),
        ])
    }
}
