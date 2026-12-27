import AppKit

final class WelcomeViewController: NSViewController {
    private let viewModel: SignInViewModel

    init(viewModel: SignInViewModel) {
        self.viewModel = viewModel
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func loadView() {
        let imageView = NSImageView(image: NSApplication.shared.applicationIconImage)
        let titleLabel = NSTextField(labelWithString: "Library")
        titleLabel.font = .preferredFont(forTextStyle: .largeTitle)
        let explanationLabel = NSTextField(labelWithString: "An example of swift-coordinator on AppKit.")
        explanationLabel.textColor = .secondaryLabelColor
        let signInButton = NSButton(title: "Sign In…", target: self, action: #selector(openForm))
        signInButton.controlSize = .large
        signInButton.keyEquivalent = "\r"

        let stackView = NSStackView(views: [imageView, titleLabel, explanationLabel, signInButton])
        stackView.orientation = .vertical
        stackView.setCustomSpacing(20, after: explanationLabel)
        stackView.translatesAutoresizingMaskIntoConstraints = false
        view = NSView()
        view.addSubview(stackView)
        NSLayoutConstraint.activate([
            imageView.widthAnchor.constraint(equalToConstant: 96),
            imageView.heightAnchor.constraint(equalToConstant: 96),
            stackView.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            stackView.centerYAnchor.constraint(equalTo: view.safeAreaLayoutGuide.centerYAnchor),
        ])
    }

    @objc private func openForm() {
        viewModel.openForm()
    }
}
