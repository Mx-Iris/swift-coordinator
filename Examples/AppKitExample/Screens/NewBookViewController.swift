import AppKit

final class NewBookViewController: NSViewController, NSTextFieldDelegate {
    private let viewModel: NewBookViewModel
    private let titleField = NSTextField()
    private let authorField = NSTextField()
    private lazy var addButton = NSButton(title: "Add", target: self, action: #selector(save))

    init(viewModel: NewBookViewModel) {
        self.viewModel = viewModel
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func loadView() {
        titleField.delegate = self
        authorField.delegate = self
        addButton.isEnabled = viewModel.canSave
        view = FormView(
            title: "New Book",
            fields: [("Title", titleField), ("Author", authorField)],
            cancelButton: NSButton(title: "Cancel", target: self, action: #selector(cancel)),
            confirmButton: addButton
        )
    }

    func controlTextDidChange(_ notification: Notification) {
        viewModel.title = titleField.stringValue
        viewModel.author = authorField.stringValue
        addButton.isEnabled = viewModel.canSave
    }

    @objc private func save() {
        viewModel.save()
    }

    @objc private func cancel() {
        viewModel.cancel()
    }
}
