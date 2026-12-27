import RxCocoa
import XCTest
// RxSwift has no Sendable annotations. Its subjects synchronize themselves, so one test sends
// an event from a background thread on purpose.
@preconcurrency import RxSwift
import SwiftCoordinator
import RxCoordinator

// Every test here runs on both platforms unchanged: the bindings are spelled the same on
// each. What differs between the platforms is in TestSupport.swift.

@MainActor
final class RouterRxTests: XCTestCase {
    func testTriggerBinderTriggersSynchronouslyOnTheMainThread() {
        let recordingRouter = RecordingRouter()
        let router: any Router<RxTestRoute> = recordingRouter
        let routes = PublishSubject<RxTestRoute>()
        let disposeBag = DisposeBag()
        routes.bind(to: router.rx.trigger()).disposed(by: disposeBag)

        routes.onNext(.first)

        XCTAssertEqual(recordingRouter.triggeredRoutes, [.first])
    }

    func testTriggerBinderHopsToTheMainThreadFromABackgroundThread() {
        let recordingRouter = RecordingRouter()
        let router: any Router<RxTestRoute> = recordingRouter
        let routes = PublishSubject<RxTestRoute>()
        let disposeBag = DisposeBag()
        routes.bind(to: router.rx.trigger()).disposed(by: disposeBag)
        let triggered = expectation(description: "route triggered")
        recordingRouter.onTrigger = { triggered.fulfill() }

        DispatchQueue.global().async {
            routes.onNext(.second)
        }
        wait(for: [triggered], timeout: 2)

        XCTAssertEqual(recordingRouter.triggeredRoutes, [.second])
        XCTAssertEqual(recordingRouter.triggeredOnMainThread, [true])
    }

    func testFixedRouteTriggerBinderTriggersItsRouteOnEveryEvent() {
        let recordingRouter = RecordingRouter()
        let router: any Router<RxTestRoute> = recordingRouter
        let taps = PublishSubject<Void>()
        let disposeBag = DisposeBag()
        taps.bind(to: router.rx.trigger(.second)).disposed(by: disposeBag)

        taps.onNext(())
        taps.onNext(())

        XCTAssertEqual(recordingRouter.triggeredRoutes, [.second, .second])
    }

    /// A concrete coordinator's `rx` is the coordinator's, which must still offer the
    /// router's binders.
    func testCoordinatorRxTriggerTriggersTheRoute() {
        let coordinator = RxTestCoordinator()
        let routes = PublishSubject<RxTestRoute>()
        let disposeBag = DisposeBag()
        routes.bind(to: coordinator.rx.trigger()).disposed(by: disposeBag)

        routes.onNext(.first)

        XCTAssertEqual(coordinator.hookRoutes, [.first])
    }

    func testCoordinatorRxFixedRouteTriggerTriggersItsRouteOnEveryEvent() {
        let coordinator = RxTestCoordinator()
        let taps = PublishSubject<Void>()
        let disposeBag = DisposeBag()
        taps.bind(to: coordinator.rx.trigger(.second)).disposed(by: disposeBag)

        taps.onNext(())
        taps.onNext(())

        XCTAssertEqual(coordinator.hookRoutes, [.second, .second])
    }

    /// A coordinator is an `NSObject`, which RxSwift gives an `rx` of its own. The type of
    /// `reactiveCoordinator` is left to inference on purpose: an annotation would pick the
    /// right `rx` even if the wrong one took precedence.
    func testCoordinatorRxIsTheCoordinatorsRatherThanTheObjects() {
        let coordinator = RxTestCoordinator()

        let reactiveCoordinator = coordinator.rx
        let reactiveObject = (coordinator as NSObject).rx

        XCTAssertTrue(type(of: reactiveCoordinator) == ReactiveCoordinator<RxTestRoute>.self)
        // The competing `rx` is in scope here, so the assertion above is not vacuous.
        XCTAssertTrue(type(of: reactiveObject) == Reactive<NSObject>.self)
    }

    /// `rx` belongs to every coordinator, not only to those with a view controller. Its type is
    /// left to inference, as above.
    func testAppCoordinatorHasTheSameRx() {
        let coordinator = RxTestAppCoordinator()
        let reactiveCoordinator = coordinator.rx
        XCTAssertTrue(type(of: reactiveCoordinator) == ReactiveCoordinator<RxTestRoute>.self)
        var emittedRoutes: [RxTestRoute] = []
        let routes = PublishSubject<RxTestRoute>()
        let disposeBag = DisposeBag()
        reactiveCoordinator.completedRoutes.subscribe(onNext: { emittedRoutes.append($0) }).disposed(by: disposeBag)
        routes.bind(to: reactiveCoordinator.trigger()).disposed(by: disposeBag)

        routes.onNext(.first)
        routes.onNext(.second)

        XCTAssertEqual(coordinator.hookRoutes, [.first, .second])
        XCTAssertEqual(emittedRoutes, [.first, .second])
    }

    func testCompletedRoutesEmitsWhenTheCompleteTransitionOverrideSkipsSuper() {
        let coordinator = RxTestCoordinator()
        var emittedRoutes: [RxTestRoute] = []
        let disposeBag = DisposeBag()
        coordinator.rx.completedRoutes.subscribe(onNext: { emittedRoutes.append($0) }).disposed(by: disposeBag)

        coordinator.trigger(.second)

        XCTAssertEqual(coordinator.hookRoutes, [.second])
        XCTAssertEqual(emittedRoutes, [.second])
    }

    /// Every access shares the coordinator's one relay, so each subscriber sees each
    /// route exactly once.
    func testEverySubscriberToCompletedRoutesSeesEachRouteOnce() {
        let coordinator = RxTestCoordinator()
        var firstSubscriberRoutes: [RxTestRoute] = []
        var secondSubscriberRoutes: [RxTestRoute] = []
        let disposeBag = DisposeBag()
        coordinator.rx.completedRoutes.subscribe(onNext: { firstSubscriberRoutes.append($0) }).disposed(by: disposeBag)
        coordinator.rx.completedRoutes.subscribe(onNext: { secondSubscriberRoutes.append($0) }).disposed(by: disposeBag)

        coordinator.trigger(.first)

        XCTAssertEqual(firstSubscriberRoutes, [.first])
        XCTAssertEqual(secondSubscriberRoutes, [.first])
    }
}
