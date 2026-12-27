#if canImport(UIKit)

import Testing
import UIKitCoordinator

private final class PlainObject {}

@MainActor
@Suite("Fallback completion")
struct FallbackCompletionTests {
    @Test("a completion handler that was called does not run again when it is released")
    func fulfilledCompletionRunsOnce() async {
        var completionCount = 0
        do {
            let fallbackCompletion = FallbackCompletion { completionCount += 1 }
            fallbackCompletion.fulfill()
            fallbackCompletion.fulfill()
        }
        #expect(completionCount == 1)

        await Task { @MainActor in }.value
        #expect(completionCount == 1)
    }

    @Test("a completion handler that is released without being called still runs once")
    func releasedCompletionRuns() async {
        var completionCount = 0
        do {
            _ = FallbackCompletion { completionCount += 1 }
        }

        await yieldToMainActor { completionCount > 0 }
        #expect(completionCount == 1)
    }

    @Test("a release handler replaces the completion only when that was not called")
    func releaseHandlerReplacesTheCompletion() async {
        var events: [String] = []
        do {
            let fulfilledCompletion = FallbackCompletion { events.append("fulfilled") } whenReleased: { events.append("unexpected") }
            fulfilledCompletion.fulfill()
            _ = FallbackCompletion { events.append("unexpected") } whenReleased: { events.append("released") }
        }

        await yieldToMainActor { events.count > 1 }
        #expect(events == ["fulfilled", "released"])
    }

    @Test("a completion handler that is kept without being called expires once, and not again when it is released")
    func keptCompletionExpires() async throws {
        var events: [String] = []
        var fallbackCompletion: FallbackCompletion? = FallbackCompletion { events.append("fulfilled") }
        fallbackCompletion?.expire(after: 0.05) { events.append("expired") }
        #expect(events.isEmpty)

        await waitOnMainActor { !events.isEmpty }
        #expect(events == ["expired"])

        fallbackCompletion?.fulfill()
        fallbackCompletion = nil
        await Task { @MainActor in }.value
        #expect(events == ["expired"])
    }

    @Test("a completion handler that was called, or released, before its time limit does not expire")
    func endedCompletionDoesNotExpire() async throws {
        var events: [String] = []
        let fulfilledCompletion = FallbackCompletion { events.append("fulfilled") }
        fulfilledCompletion.expire(after: 0.05) { events.append("unexpected") }
        fulfilledCompletion.fulfill()
        do {
            let releasedCompletion = FallbackCompletion { events.append("released") }
            releasedCompletion.expire(after: 0.05) { events.append("unexpected") }
        }

        try await Task.sleep(nanoseconds: 200_000_000)
        #expect(events == ["fulfilled", "released"])
    }

    @Test("a time limit keeps nothing alive that the handlers capture")
    func timeLimitRetainsNothing() {
        weak var capturedObject: PlainObject?
        do {
            let object = PlainObject()
            capturedObject = object
            let fallbackCompletion = FallbackCompletion { withExtendedLifetime(object) {} }
            fallbackCompletion.expire(after: 60) { withExtendedLifetime(object) {} }
            fallbackCompletion.fulfill()
        }

        #expect(capturedObject == nil)
    }
}

#endif
