import AppKit

/// The content of a sheet: labelled fields, and two buttons below them.
final class FormView: NSView {
    init(title: String, fields: [(label: String, field: NSTextField)], cancelButton: NSButton, confirmButton: NSButton) {
        super.init(frame: .zero)
        let titleLabel = NSTextField(labelWithString: title)
        titleLabel.font = .preferredFont(forTextStyle: .headline)

        let gridView = NSGridView(views: fields.map { [NSTextField(labelWithString: $0.label + ":"), $0.field] })
        gridView.rowAlignment = .firstBaseline
        gridView.column(at: 0).xPlacement = .trailing

        cancelButton.keyEquivalent = "\u{1b}"
        confirmButton.keyEquivalent = "\r"
        let buttons = NSStackView(views: [cancelButton, confirmButton])

        let stackView = NSStackView(views: [titleLabel, gridView, buttons])
        stackView.orientation = .vertical
        stackView.spacing = 16
        stackView.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
        stackView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stackView)
        NSLayoutConstraint.activate(fields.map { $0.field.widthAnchor.constraint(equalToConstant: 240) } + [
            stackView.topAnchor.constraint(equalTo: topAnchor),
            stackView.leadingAnchor.constraint(equalTo: leadingAnchor),
            stackView.trailingAnchor.constraint(equalTo: trailingAnchor),
            stackView.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}
