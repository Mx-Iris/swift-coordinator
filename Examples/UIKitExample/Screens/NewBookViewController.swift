import UIKit

final class NewBookViewController: UIViewController {
    private let viewModel: NewBookViewModel
    private lazy var saveItem = UIBarButtonItem(systemItem: .save, primaryAction: UIAction { [viewModel] _ in viewModel.save() })

    init(viewModel: NewBookViewModel) {
        self.viewModel = viewModel
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "New Book"
        view.backgroundColor = .systemGroupedBackground
        navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .cancel, primaryAction: UIAction { [viewModel] _ in viewModel.cancel() })
        navigationItem.rightBarButtonItem = saveItem
        saveItem.isEnabled = viewModel.canSave
        view.addForm([
            field("Title", for: \.title),
            field("Author", for: \.author),
        ])
    }

    private func field(_ placeholder: String, for keyPath: ReferenceWritableKeyPath<NewBookViewModel, String>) -> UITextField {
        let textField = UITextField.formField(placeholder: placeholder)
        textField.addAction(UIAction { [weak self, weak textField] _ in
            guard let self else { return }
            viewModel[keyPath: keyPath] = textField?.text ?? ""
            saveItem.isEnabled = viewModel.canSave
        }, for: .editingChanged)
        return textField
    }
}
