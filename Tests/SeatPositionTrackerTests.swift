import CoreGraphics
import XCTest

@testable import DorsoCore

final class SeatPositionTrackerTests: XCTestCase {
    func testRestReturnRequiresUsualPosition() {
        var tracker = SeatPositionTracker()
        tracker.observeUsualPosition(CGPoint(x: 0.5, y: 0.55), uptime: 10, stablePresence: true)
        tracker.beginRest(uptime: 12)

        XCTAssertFalse(tracker.matchesRestPosition(CGPoint(x: 0.8, y: 0.55)))
        XCTAssertFalse(tracker.matchesRestPosition(CGPoint(x: 0.5, y: 0.8)))
        XCTAssertFalse(tracker.matchesRestPosition(nil))
        XCTAssertTrue(tracker.matchesRestPosition(CGPoint(x: 0.55, y: 0.5)))
    }

    func testMissingOrStaleReferenceCannotEndRestAutomatically() {
        var tracker = SeatPositionTracker()
        tracker.observeUsualPosition(CGPoint(x: 0.5, y: 0.5), uptime: 10, stablePresence: false)
        tracker.beginRest(uptime: 11)
        XCTAssertFalse(tracker.matchesRestPosition(CGPoint(x: 0.5, y: 0.5)))

        tracker.observeUsualPosition(CGPoint(x: 0.5, y: 0.5), uptime: 10, stablePresence: true)
        tracker.beginRest(uptime: 20)
        XCTAssertFalse(tracker.matchesRestPosition(CGPoint(x: 0.5, y: 0.5)))
    }
}
