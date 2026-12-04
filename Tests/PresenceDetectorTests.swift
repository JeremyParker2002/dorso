import XCTest

@testable import DorsoCore

final class PresenceDetectorTests: XCTestCase {
    func testBriefDetectionLossPausesBeforeAway() {
        var detector = PresenceDetector()

        XCTAssertNil(detector.observe(detected: true, uptime: 0, awayThreshold: 3))
        XCTAssertEqual(detector.observe(detected: true, uptime: 1, awayThreshold: 3), .present)
        XCTAssertEqual(detector.observe(detected: false, uptime: 2, awayThreshold: 3), .unknown)
        XCTAssertNil(detector.observe(detected: false, uptime: 3.5, awayThreshold: 3))
        XCTAssertNil(detector.observe(detected: false, uptime: 4.9, awayThreshold: 3))
        XCTAssertEqual(detector.observe(detected: false, uptime: 5, awayThreshold: 3), .away)
        XCTAssertNil(detector.observe(detected: true, uptime: 6, awayThreshold: 3))
        XCTAssertEqual(detector.observe(detected: true, uptime: 7, awayThreshold: 3), .present)
    }

    func testResetDiscardsOldObservationWindow() {
        var detector = PresenceDetector()
        _ = detector.observe(detected: true, uptime: 0, awayThreshold: 3)
        _ = detector.observe(detected: true, uptime: 1, awayThreshold: 3)

        XCTAssertEqual(detector.reset(), .unknown)
        XCTAssertNil(detector.observe(detected: true, uptime: 100, awayThreshold: 3))
        XCTAssertEqual(detector.observe(detected: true, uptime: 101, awayThreshold: 3), .present)
    }

    func testObservationGapDiscardsPresenceAndAwayEvidence() {
        var detector = PresenceDetector()
        _ = detector.observe(detected: true, uptime: 0, awayThreshold: 3)
        XCTAssertEqual(detector.observe(detected: true, uptime: 1, awayThreshold: 3), .present)

        XCTAssertEqual(detector.observe(detected: true, uptime: 10, awayThreshold: 3), .unknown)
        XCTAssertEqual(detector.observe(detected: true, uptime: 11, awayThreshold: 3), .present)
        _ = detector.observe(detected: false, uptime: 12, awayThreshold: 3)
        _ = detector.observe(detected: false, uptime: 13.5, awayThreshold: 3)
        XCTAssertEqual(detector.observe(detected: false, uptime: 15, awayThreshold: 3), .away)

        XCTAssertEqual(detector.observe(detected: false, uptime: 20, awayThreshold: 3), .unknown)
        XCTAssertNil(detector.observe(detected: false, uptime: 21, awayThreshold: 3))
        XCTAssertEqual(detector.observe(detected: false, uptime: 23, awayThreshold: 3), .away)
        XCTAssertEqual(detector.observe(detected: true, uptime: 30, awayThreshold: 3), .unknown)
        XCTAssertEqual(detector.observe(detected: true, uptime: 31, awayThreshold: 3), .present)
    }
}
