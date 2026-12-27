import UIKit
import UIKitCoordinator

/// The one route the coordinators in these tests need. Everything else is performed as a
/// transition.
enum HostedTestRoute: Routable {
    /// Dismisses the coordinator the route is triggered on.
    case close
}

/// The events of one test, in the order they happened.
@MainActor
final class EventLog {
    private(set) var events: [String] = []

    func append(_ event: String) {
        events.append(event)
    }
}

/// A coordinator that records when it is presented.
@MainActor
final class RecordingViewCoordinator: ViewCoordinator<HostedTestRoute, BasicViewTransition> {
    private(set) var presentationCallbackCount = 0

    /// Weak, so that a coordinator shown in a window does not keep that window alive.
    private(set) weak var lastPresentationContext: AnyObject?

    var onPresented: () -> Void = {}

    init(rootViewController: UIViewController = UIViewController()) {
        super.init(rootViewController: rootViewController, initialRoute: nil)
    }

    override func prepareTransition(for route: HostedTestRoute) -> BasicViewTransition {
        switch route {
        case .close:
            return .dismiss()
        }
    }

    override func presented(from presentable: (any Presentable)?) {
        presentationCallbackCount += 1
        lastPresentationContext = presentable.map { $0 as AnyObject }
        onPresented()
    }
}

extension CoordinatorNode {
    func hasChild(_ coordinator: CoordinatorNode) -> Bool {
        children.contains { $0 === coordinator }
    }
}

/// A view controller that knows whether it has appeared. A tab bar controller animates the
/// change between two tabs only after that.
final class AppearanceRecordingViewController: UIViewController {
    private(set) var hasAppeared = false

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        hasAppeared = true
    }
}
