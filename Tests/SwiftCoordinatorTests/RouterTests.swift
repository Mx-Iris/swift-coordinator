import Foundation
import SwiftCoordinator
import Testing

private enum DocumentRoute: Routable, Codable, Equatable {
    case list
    case detail(documentName: String)
}

/// A router written with nothing but `SwiftCoordinator` imported.
@MainActor
private final class RecordingRouter: Router {
    private(set) var triggeredRoutes: [DocumentRoute] = []
    private(set) var triggeredAnimated: [Bool] = []

    func trigger(_ route: DocumentRoute, with options: TransitionOptions, completion: PresentationHandler?) {
        triggeredRoutes.append(route)
        triggeredAnimated.append(options.animated)
        completion?()
    }
}

struct RouterTests {
    @MainActor
    @Test("a custom router needs only the core module")
    func customRouterReceivesRoutes() {
        let recordingRouter = RecordingRouter()
        let router: any Router<DocumentRoute> = recordingRouter
        var completionCount = 0

        router.trigger(.list) { completionCount += 1 }
        router.trigger(.detail(documentName: "Notes"), with: TransitionOptions(animated: false))

        #expect(recordingRouter.triggeredRoutes == [.list, .detail(documentName: "Notes")])
        #expect(recordingRouter.triggeredAnimated == [true, false])
        #expect(completionCount == 1)
    }

    @MainActor
    @Test("triggerAndWait returns after the route has been triggered")
    func triggerAndWaitReturnsAfterTheRoute() async {
        let recordingRouter = RecordingRouter()

        await recordingRouter.triggerAndWait(.list)

        #expect(recordingRouter.triggeredRoutes == [.list])
    }

    @MainActor
    @Test("a router existential crosses concurrency domains as a Sendable value")
    func routerExistentialIsSendable() async {
        let recordingRouter = RecordingRouter()
        let sentRouter = SentRouter(router: recordingRouter)

        await Task.detached {
            await sentRouter.router.triggerAndWait(.list)
        }.value

        #expect(recordingRouter.triggeredRoutes == [.list])
    }
}

/// Holds only if `any Router` itself is `Sendable`. Were it not, the compiler would flag
/// the stored property: a warning in the Swift 5 language mode, an error in Swift 6.
private struct SentRouter: Sendable {
    let router: any Router<DocumentRoute>
}

struct RoutableTests {
    /// Synchronous and nonisolated on purpose: a route whose conformances were isolated to
    /// the main actor could not be compared or encoded here.
    private nonisolated static func roundTrip(_ route: DocumentRoute) throws -> (isEqual: Bool, ranOnMainThread: Bool) {
        let encodedRoute = try JSONEncoder().encode(route)
        let decodedRoute = try JSONDecoder().decode(DocumentRoute.self, from: encodedRoute)
        return (decodedRoute == route, Thread.isMainThread)
    }

    @Test("routes are compared and encoded off the main thread")
    func routesWorkOffTheMainThread() async throws {
        let outcome = try await Task.detached {
            try Self.roundTrip(.detail(documentName: "Notes"))
        }.value

        #expect(outcome.isEqual)
        #expect(!outcome.ranOnMainThread)
    }
}
