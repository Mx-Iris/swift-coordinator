import UIKit

/// The event that `NSApplication` has handled last, which it retains, together with the window of
/// that event.
///
/// In an application the next event replaces it, as soon as the pointer moves. None is handled
/// while a test runs, so a window that has just closed would stay in memory until the test ends,
/// whether or not the library retains it.
///
/// AppKit cannot be imported on Mac Catalyst, so this goes through the Objective-C runtime.
@MainActor
enum AppKitCurrentEvent {
    /// Has `NSApplication` handle an event that belongs to no window. Returns whether that is now
    /// the one it retains.
    static func replace() -> Bool {
        // The event it replaces is autoreleased.
        autoreleasepool {
            handleEventWithoutWindow()
        }
    }

    private static func handleEventWithoutWindow() -> Bool {
        guard
            let applicationClass = NSClassFromString("NSApplication") as? NSObject.Type,
            let sharedApplication = applicationClass.value(forKey: "sharedApplication") as? NSObject,
            let eventClass: AnyObject = NSClassFromString("NSEvent")
        else { return false }
        let application = unsafeBitCast(sharedApplication, to: (any ApplicationMethods).self)
        let events = unsafeBitCast(eventClass, to: (any EventClassMethods).self)
        guard let event = events.otherEvent(
            type: applicationDefinedEventType,
            location: .zero,
            modifierFlags: 0,
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: 0,
            context: nil,
            subtype: 0,
            data1: 0,
            data2: 0
        ) else { return false }
        application.postEvent(event, atStart: true)
        // A copy of the posted one.
        guard let handledEvent = application.nextEvent(
            matchingMask: 1 << UInt64(applicationDefinedEventType),
            until: nil,
            inMode: RunLoop.Mode.default.rawValue,
            dequeue: true
        ) else { return false }
        return application.currentEvent === handledEvent
    }

    /// `NSEvent.EventType.applicationDefined`.
    private static let applicationDefinedEventType: UInt = 15
}

/// The methods of `NSApplication` that are needed here.
@MainActor
@objc private protocol ApplicationMethods {
    var currentEvent: AnyObject? { get }

    @objc(postEvent:atStart:)
    func postEvent(_ event: AnyObject, atStart: Bool)

    @objc(nextEventMatchingMask:untilDate:inMode:dequeue:)
    func nextEvent(matchingMask mask: UInt64, until expirationDate: Date?, inMode mode: String, dequeue: Bool) -> AnyObject?
}

/// The class methods of `NSEvent` that are needed here, called on the class object.
@MainActor
@objc private protocol EventClassMethods {
    @objc(otherEventWithType:location:modifierFlags:timestamp:windowNumber:context:subtype:data1:data2:)
    func otherEvent(
        type: UInt,
        location: CGPoint,
        modifierFlags: UInt,
        timestamp: TimeInterval,
        windowNumber: Int,
        context: AnyObject?,
        subtype: Int16,
        data1: Int,
        data2: Int
    ) -> AnyObject?
}
