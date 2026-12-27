import UIKit
import UIKitCoordinator
import XCTest

/// The library's part in swiping back, with UIKit's real transitions. The gesture is simulated:
/// the navigation controller has a recognizer that the tests send the states of.
@MainActor
final class PopGestureHostedTests: HostedTestCase {
    // MARK: Swiping back with a custom animation

    func testSwipeBackThatEndsPops() async throws {
        let fixture = try await makeFixture()

        try fixture.beginSwipe()
        try await waitUntil("the pop is interactive") { fixture.navigationController.transitionCoordinator?.isInteractive == true }
        fixture.gestureRecognizer.simulatedVelocity = 10_000
        fixture.gestureRecognizer.send(.ended)

        try await waitUntil("the pop ends") { fixture.navigationController.transitionCoordinator == nil }
        XCTAssertEqual(fixture.navigationController.viewControllers, [fixture.bottomViewController])
        try await waitUntil("the popped coordinator is pruned") { fixture.coordinator.children.isEmpty }
        XCTAssertNil(fixture.dismissalAnimation.interactionController)
    }

    func testCancelledSwipeBackKeepsThePage() async throws {
        let fixture = try await makeFixture()

        try fixture.beginSwipe()
        try await waitUntil("the pop is interactive") { fixture.navigationController.transitionCoordinator?.isInteractive == true }
        fixture.gestureRecognizer.send(.cancelled)

        try await assertPageIsKept(in: fixture)
    }

    /// UIKit asks for the interaction controller only in a later turn of the run loop. Cancelling
    /// it before that has no effect.
    func testSwipeBackCancelledInTheTurnItBeganIn() async throws {
        let fixture = try await makeFixture()

        try fixture.beginSwipe()
        fixture.gestureRecognizer.send(.cancelled)

        try await assertPageIsKept(in: fixture)
    }

    /// UIKit has not laid the pushed page out yet, and puts the pop off until it has.
    func testSwipeBackCancelledInTheTurnThePageWasPushedIn() async throws {
        let fixture = PopGestureFixture()
        try await makeVisibleWindow(rootViewController: fixture.navigationController)

        fixture.coordinator.performTransition(.push(fixture.pushedCoordinator, animation: fixture.animation), with: TransitionOptions(animated: false))
        try fixture.beginSwipe()
        fixture.gestureRecognizer.send(.cancelled)

        try await assertPageIsKept(in: fixture)
    }

    /// Too slow and too short to pop.
    func testSwipeBackEndedInTheTurnItBeganIn() async throws {
        let fixture = try await makeFixture()

        try fixture.beginSwipe()
        fixture.gestureRecognizer.send(.ended)

        try await assertPageIsKept(in: fixture)
    }

    /// Checks that the pop was taken back, and that the next one works.
    private func assertPageIsKept(in fixture: PopGestureFixture, file: StaticString = #filePath, line: UInt = #line) async throws {
        let isPopped = await becomesTrue(within: 1) {
            fixture.navigationController.transitionCoordinator == nil && fixture.navigationController.viewControllers.count == 1
        }
        XCTAssertFalse(isPopped, "The page was popped although the gesture was cancelled", file: file, line: line)
        XCTAssertNil(fixture.navigationController.transitionCoordinator, file: file, line: line)
        XCTAssertNil(fixture.dismissalAnimation.interactionController, file: file, line: line)
        XCTAssertTrue(fixture.navigationController.topViewController === fixture.pushedCoordinator.rootViewController, file: file, line: line)
        XCTAssertTrue(fixture.coordinator.hasChild(fixture.pushedCoordinator), file: file, line: line)

        try await perform(.pop(), on: fixture.coordinator, file: file, line: line)
        XCTAssertEqual(fixture.navigationController.viewControllers, [fixture.bottomViewController], file: file, line: line)
    }

    private func makeFixture(file: StaticString = #filePath, line: UInt = #line) async throws -> PopGestureFixture {
        let fixture = PopGestureFixture()
        try await makeVisibleWindow(rootViewController: fixture.navigationController, file: file, line: line)
        try await perform(.push(fixture.pushedCoordinator, animation: fixture.animation), on: fixture.coordinator, file: file, line: line)
        return fixture
    }

    // MARK: Handing the gestures back

    /// After a custom animation UIKit can refuse its own gestures, until it has performed one of
    /// its own.
    func testPopGestureIsHandedBackAfterATransitionWithASystemAnimation() async throws {
        let fixture = PopGestureFixture()
        let systemDelegate = fixture.navigationController.systemPopGestureDelegate
        try await makeVisibleWindow(rootViewController: fixture.navigationController)
        let animation = ViewControllerAnimation(presentation: makeFadeAnimation(), dismissal: nil)

        try await perform(.push(UIViewController(), animation: animation), on: fixture.coordinator)
        try await waitUntil("the custom push has been reported") { fixture.navigationController.transitionCoordinator == nil }
        XCTAssertFalse(fixture.gestureRecognizer.delegate === systemDelegate)

        try await perform(.push(UIViewController()), on: fixture.coordinator)

        try await waitUntil("the gesture is handed back", timeout: 2) { fixture.gestureRecognizer.delegate === systemDelegate }
        withExtendedLifetime(animation) {}
    }
}

/// A navigation coordinator, a page to push with a dismissal animation, and the gesture.
@MainActor
private final class PopGestureFixture {
    let bottomViewController = UIViewController()
    let navigationController = SwipeableNavigationController()
    let coordinator: NavigationCoordinator<HostedTestRoute>
    let pushedCoordinator = RecordingViewCoordinator()
    let dismissalAnimation = makeFadeAnimation()
    /// Retained here, because view controllers reference their animation weakly.
    let animation: ViewControllerAnimation

    var gestureRecognizer: SimulatedPopGestureRecognizer {
        navigationController.simulatedPopGestureRecognizer
    }

    init() {
        animation = ViewControllerAnimation(presentation: nil, dismissal: dismissalAnimation)
        navigationController.viewControllers = [bottomViewController]
        coordinator = NavigationCoordinator(rootViewController: navigationController, initialRoute: nil)
    }

    func beginSwipe(file: StaticString = #filePath, line: UInt = #line) throws {
        let gestureDelegate = try XCTUnwrap(gestureRecognizer.delegate, file: file, line: line)
        XCTAssertEqual(gestureDelegate.gestureRecognizerShouldBegin?(gestureRecognizer), true, file: file, line: line)
        gestureRecognizer.send(.began)
    }
}

@MainActor
private func makeFadeAnimation() -> InteractiveTransitionAnimation {
    InteractiveTransitionAnimation(duration: 0.3) { context in
        guard let enteringView = context.view(forKey: .to) else {
            context.completeTransition(false)
            return
        }
        enteringView.frame = context.containerView.bounds
        enteringView.alpha = 0
        context.containerView.addSubview(enteringView)
        UIView.animate(withDuration: 0.3) {
            enteringView.alpha = 1
        } completion: { _ in
            context.completeTransition(!context.transitionWasCancelled)
        }
    }
}

// MARK: - Stand-ins

/// A navigation controller whose pop gesture the test performs.
private final class SwipeableNavigationController: UINavigationController {
    let systemPopGestureDelegate = SystemPopGestureDelegate()
    private(set) lazy var simulatedPopGestureRecognizer: SimulatedPopGestureRecognizer = {
        let gestureRecognizer = SimulatedPopGestureRecognizer()
        gestureRecognizer.delegate = systemPopGestureDelegate
        gestureRecognizer.addTarget(systemPopGestureDelegate, action: #selector(SystemPopGestureDelegate.handleNavigationTransition(_:)))
        return gestureRecognizer
    }()

    override var interactivePopGestureRecognizer: UIGestureRecognizer? {
        simulatedPopGestureRecognizer
    }
}

/// Stands in for UIKit's own delegate and target of the gesture recognizer.
private final class SystemPopGestureDelegate: NSObject, UIGestureRecognizerDelegate {
    @objc
    func handleNavigationTransition(_ gestureRecognizer: UIGestureRecognizer) {}
}

/// A pan gesture recognizer that sends its actions when the test says so.
private final class SimulatedPopGestureRecognizer: UIPanGestureRecognizer {
    private struct TargetAction {
        weak var target: NSObject?
        let action: Selector
    }

    private var targetActions: [TargetAction] = []
    private var simulatedState = UIGestureRecognizer.State.possible
    var simulatedVelocity: CGFloat = 0

    override var state: UIGestureRecognizer.State {
        get { simulatedState }
        set { simulatedState = newValue }
    }

    init() {
        super.init(target: nil, action: nil)
    }

    override func translation(in view: UIView?) -> CGPoint { .zero }
    override func velocity(in view: UIView?) -> CGPoint { CGPoint(x: simulatedVelocity, y: 0) }

    override func addTarget(_ target: Any, action: Selector) {
        super.addTarget(target, action: action)
        targetActions.append(TargetAction(target: target as? NSObject, action: action))
    }

    override func removeTarget(_ target: Any?, action: Selector?) {
        super.removeTarget(target, action: action)
        targetActions.removeAll { $0.target === target as AnyObject && $0.action == action }
    }

    func send(_ state: UIGestureRecognizer.State) {
        simulatedState = state
        for targetAction in targetActions {
            _ = targetAction.target?.perform(targetAction.action, with: self)
        }
    }
}
