import UIKit

/// Any name will do. Signing in replaces the content of the window, which closes this form.
final class SignInViewController: UIViewController {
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
        title = "Sign In"
        view.backgroundColor = .systemGroupedBackground
        navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .cancel, primaryAction: UIAction { [viewModel] _ in viewModel.cancel() })
        let nameField = UITextField.formField(placeholder: "Name")
        let signInButton = UIButton(configuration: .borderedProminent(), primaryAction: UIAction(title: "Sign In") { [viewModel] _ in
            viewModel.signIn()
        })
        view.addForm([nameField, signInButton])
    }
}

extension UITextField {
    static func formField(placeholder: String) -> UITextField {
        let textField = UITextField()
        textField.placeholder = placeholder
        textField.borderStyle = .roundedRect
        textField.font = .preferredFont(forTextStyle: .body)
        textField.adjustsFontForContentSizeCategory = true
        return textField
    }
}

extension UIView {
    /// Stacks `views` below each other at the top of the view.
    func addForm(_ views: [UIView], alignment: UIStackView.Alignment = .fill) {
        let stackView = UIStackView(arrangedSubviews: views)
        stackView.axis = .vertical
        stackView.alignment = alignment
        stackView.spacing = 16
        stackView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stackView)
        NSLayoutConstraint.activate([
            stackView.topAnchor.constraint(equalTo: safeAreaLayoutGuide.topAnchor, constant: 24),
            stackView.leadingAnchor.constraint(equalTo: layoutMarginsGuide.leadingAnchor),
            stackView.trailingAnchor.constraint(equalTo: layoutMarginsGuide.trailingAnchor),
        ])
    }
}
