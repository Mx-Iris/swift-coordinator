#if canImport(UIKit)

import Testing
import UIKit
import UIKitCoordinator

// There is no application here to perform these on, and only UIKit creates scenes: what the
// system does with a request is tested in TestHost.

@MainActor
@Suite("Application transitions")
struct AppTransitionTests {
    @Test("no transition names a scene, so none adopts or holds its coordinator")
    func transitionsNameNoPresentables() {
        let scenePresentable = UnavailableScenePresentable()

        #expect(AppTransition.openScene(userActivity: NSUserActivity(activityType: "test")).presentables.isEmpty)
        #expect(AppTransition.activateScene(scenePresentable).presentables.isEmpty)
        #expect(AppTransition.closeScene(scenePresentable).presentables.isEmpty)
    }

    @Test("a refused request lets the next step run, all before the call returns")
    func refusedRequestLetsTheNextStepRun() async {
        var events: [String] = []
        let refusedRequest = Transition<NSObject> { _, completion in
            SceneRequest.perform("open a scene", completion: completion) { errorHandler in
                errorHandler(RefusedRequestError())
            }
        }
        let chain = Transition<NSObject>.multiple([refusedRequest, .perform { events.append("next step") }])

        chain.perform(on: NSObject(), with: .default) { events.append("completion") }
        #expect(events == ["next step", "completion"])

        // The error handler has been released too.
        await Task { @MainActor in }.value
        #expect(events == ["next step", "completion"])
    }
}

private struct RefusedRequestError: Error {}

/// Stands for a scene that must not be asked for before a transition is performed.
@MainActor
private final class UnavailableScenePresentable: ScenePresentable {
    var windowScene: UIWindowScene? {
        fatalError("There are no scenes outside an application.")
    }
}

#endif
