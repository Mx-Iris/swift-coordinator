import UIKit
import UIKitCoordinator

final class SettingsViewController: UIViewController {
    weak var router: (any Router<HomeRoute>)?

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Settings"
        view.backgroundColor = .systemGroupedBackground
        view.addForm(buttons)
    }

    private var buttons: [UIButton] {
        let signOutButton = UIButton(configuration: .bordered(), primaryAction: UIAction(title: "Sign Out in Every Window") { [weak self] _ in
            self?.router?.trigger(.signOut)
        })
        // Not on an iPhone, where an app has one window.
        guard UIApplication.shared.supportsMultipleScenes else { return [signOutButton] }
        let newWindowButton = UIButton(configuration: .bordered(), primaryAction: UIAction(title: "New Window") { [weak self] _ in
            self?.router?.trigger(.newWindow)
        })
        return [newWindowButton, signOutButton]
    }
}
