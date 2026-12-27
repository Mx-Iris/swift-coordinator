import AppKit

/// Any name will do. Signing in replaces the content of the window, which closes this sheet.
final class SignInViewController: NSViewController {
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
        view = FormView(
            title: "Sign In",
            fields: [("Name", NSTextField())],
            cancelButton: NSButton(title: "Cancel", target: self, action: #selector(cancel)),
            confirmButton: NSButton(title: "Sign In", target: self, action: #selector(signIn))
        )
    }

    @objc private func signIn() {
        viewModel.signIn()
    }

    @objc private func cancel() {
        viewModel.cancel()
    }
}
