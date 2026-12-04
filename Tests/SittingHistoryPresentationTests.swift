import XCTest

@testable import DorsoCore

final class SittingHistoryPresentationTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_780_000_000)

    private func period(_ from: TimeInterval, _ to: TimeInterval, _ seconds: TimeInterval, posture: Int = 0)
        -> SittingPeriod
    {
        SittingPeriod(
            startedAt: start.addingTimeInterval(from), endedAt: start.addingTimeInterval(to),
            seconds: seconds, postureEventCount: posture)
    }

    func testTimestampJitterCompactsRawPeriodsWithoutChangingTotals() {
        let raw = [period(0, 1, 1), period(0.9999, 2, 1, posture: 1), period(2.0001, 3, 1)]
        let compacted = SittingPeriod.coalesced(raw, maximumGap: 0.25, maximumOverlap: 0.25)
        XCTAssertEqual(compacted.count, 1)
        XCTAssertEqual(compacted[0].seconds, 3)
        XCTAssertEqual(compacted[0].postureEventCount, 1)
    }

    func testPresentationGroupsWorkAndHidesBriefAwayFlicker() {
        var day = SittingDailyStats(dayKey: "2026-12-01")
        day.presentPeriods = [period(0, 120, 120), period(180, 240, 60), period(700, 760, 60)]
        day.awayPeriods = [period(120, 125, 5), period(130, 170, 40)]
        let sessions = SittingHistoryPresentation.workSessions(day)
        XCTAssertEqual(sessions.count, 2)
        XCTAssertEqual(sessions[0].seconds, 180)
        XCTAssertEqual(SittingHistoryPresentation.awayEpisodes(day).count, 1)
    }
}
