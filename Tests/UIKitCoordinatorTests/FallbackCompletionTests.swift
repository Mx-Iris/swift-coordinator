#if canImport(UIKit)

import Testing
import UIKitCoordinator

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
}

#endif
