import UIKit

final class WelcomeViewController: UIViewController {
    private let viewModel: SignInViewModel

    init(viewModel: SignInViewModel) {
        self.viewModel = viewModel
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        var configuration = UIContentUnavailableConfiguration.empty()
        configuration.image = UIImage(systemName: "books.vertical")
        configuration.text = "Library"
        configuration.secondaryText = "An example of swift-coordinator on UIKit."
        configuration.button = .borderedProminent()
        configuration.button.title = "Sign In…"
        configuration.buttonProperties.primaryAction = UIAction { [viewModel] _ in viewModel.openForm() }
        contentUnavailableConfiguration = configuration
    }
}
