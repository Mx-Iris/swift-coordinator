import UIKit

final class FactsViewController: UIViewController {
    private let facts: [(name: String, value: String)]

    init(facts: [(name: String, value: String)]) {
        self.facts = facts
        super.init(nibName: nil, bundle: nil)
        preferredContentSize = CGSize(width: 280, height: 140)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.addForm(facts.map { fact in
            var configuration = UIListContentConfiguration.valueCell()
            configuration.text = fact.name
            configuration.secondaryText = fact.value
            return UIListContentView(configuration: configuration)
        })
    }
}
