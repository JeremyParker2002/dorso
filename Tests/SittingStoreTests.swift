import Foundation
import XCTest

@testable import DorsoCore

final class SittingStoreTests: XCTestCase {
    private var directory: URL!
    private var fileURL: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("SittingStoreTests-\(UUID().uuidString)", isDirectory: true)
        fileURL = directory.appendingPathComponent("nested/sitting.json")
    }

    override func tearDownWithError() throws {
        if let directory {
            try? FileManager.default.removeItem(at: directory)
        }
        directory = nil
        fileURL = nil
        try super.tearDownWithError()
    }

    func testMissingFileReturnsDefaultsWithoutCreatingData() throws {
        let snapshot = try SittingStore(fileURL: fileURL).load()

        XCTAssertEqual(snapshot, SittingSnapshot())
        XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL.path))
    }

    func testRoundTripPreservesSettingsSessionAndTwoDaysOfStats() throws {
        var snapshot = SittingSnapshot()
        snapshot.settings.reminderInterval = 60 * 60
        snapshot.settings.longAwayResetInterval = 10 * 60
        snapshot.settings.soundEnabled = false
        snapshot.settings.blurOnReminder = true
        snapshot.cycleSeconds = 42 * 60
        snapshot.isResting = true
        snapshot.restStartedAt = Date(timeIntervalSince1970: 1_783_353_600)
        snapshot.snoozeRemainingSeconds = 5 * 60
        snapshot.reminderDue = true
        snapshot.reminderAnnounced = true
        snapshot.lastDailySummaryDayKey = "2026-11-07"
        snapshot.dailyStats = [
            "2026-11-06": SittingDailyStats(
                dayKey: "2026-11-06", presentSeconds: 120, manualRestCount: 1,
                automaticRestCount: 2,
                longestContinuousSeconds: 75, reminderCount: 4),
            "2026-11-07": SittingDailyStats(dayKey: "2026-11-07", presentSeconds: 75, manualRestCount: 2),
        ]

        let store = SittingStore(fileURL: fileURL)
        try store.save(snapshot)

        XCTAssertEqual(try SittingStore(fileURL: fileURL).load(), snapshot)
        let attributes = try FileManager.default.attributesOfItem(atPath: fileURL.path)
        XCTAssertEqual(attributes[.posixPermissions] as? Int, 0o600)
        let directoryAttributes = try FileManager.default.attributesOfItem(
            atPath: fileURL.deletingLastPathComponent().path)
        XCTAssertEqual(directoryAttributes[.posixPermissions] as? Int, 0o700)

        snapshot.cycleSeconds = 0
        snapshot.reminderDue = false
        try store.save(snapshot)
        XCTAssertEqual(try store.load(), snapshot)
    }

    func testOldSnapshotWithoutRestingFieldLoadsAsNotResting() throws {
        let oldSnapshot = try JSONEncoder().encode(SittingSnapshot())
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: oldSnapshot) as? [String: Any])
        object.removeValue(forKey: "isResting")
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONSerialization.data(withJSONObject: object).write(to: fileURL)
        XCTAssertFalse(try SittingStore(fileURL: fileURL).load().isResting)
    }

    func testOldDailyStatsWithoutLongestContinuousTimeStillLoads() throws {
        var snapshot = SittingSnapshot()
        snapshot.dailyStats["2026-11-06"] = SittingDailyStats(
            dayKey: "2026-11-06", presentSeconds: 120, manualRestCount: 1)
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(snapshot).write(to: fileURL)

        let loaded = try SittingStore(fileURL: fileURL).load()
        XCTAssertNil(loaded.dailyStats["2026-11-06"]?.longestContinuousSeconds)
        XCTAssertEqual(loaded.dailyStats["2026-11-06"]?.presentSeconds, 120)
    }

    func testOldDailyStatsWithoutReminderCountStaysUnknown() throws {
        var snapshot = SittingSnapshot()
        snapshot.dailyStats["2026-11-06"] = SittingDailyStats(dayKey: "2026-11-06", presentSeconds: 120)
        let data = try JSONEncoder().encode(snapshot)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        var dailyStats = try XCTUnwrap(object["dailyStats"] as? [String: [String: Any]])
        dailyStats["2026-11-06"]?.removeValue(forKey: "reminderCount")
        dailyStats["2026-11-06"]?.removeValue(forKey: "automaticRestCount")
        for key in ["presentPeriods", "awayPeriods", "restPeriods", "postureEventCount", "blurEventCount"] {
            dailyStats["2026-11-06"]?.removeValue(forKey: key)
        }
        object["dailyStats"] = dailyStats
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONSerialization.data(withJSONObject: object).write(to: fileURL)

        let loaded = try SittingStore(fileURL: fileURL).load()
        XCTAssertNil(loaded.dailyStats["2026-11-06"]?.reminderCount)
        XCTAssertEqual(loaded.dailyStats["2026-11-06"]?.automaticRestCount, 0)
        XCTAssertEqual(loaded.dailyStats["2026-11-06"]?.presentPeriods, [])
        XCTAssertEqual(loaded.dailyStats["2026-11-06"]?.postureEventCount, 0)
    }

    func testCorruptFileThrowsAndDoesNotOverwriteIt() throws {
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let corruptData = Data("{not-json".utf8)
        try corruptData.write(to: fileURL)

        XCTAssertThrowsError(try SittingStore(fileURL: fileURL).load())
        XCTAssertEqual(try Data(contentsOf: fileURL), corruptData)
    }

    func testLegacySnapshotWithoutAnnouncementFlagStillLoads() throws {
        var snapshot = SittingSnapshot()
        snapshot.reminderDue = true
        let data = try JSONEncoder().encode(snapshot)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertNil(object["reminderAnnounced"])

        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: fileURL)
        let restored = try SittingStore(fileURL: fileURL).load()
        XCTAssertTrue(restored.reminderDue)
        XCTAssertNil(restored.reminderAnnounced)
    }

    func testExistingSettingsWithoutBlurChoiceLoadWithBlurOff() throws {
        var snapshot = SittingSnapshot()
        snapshot.settings.reminderInterval = 25 * 60
        snapshot.cycleSeconds = 100
        let data = try JSONEncoder().encode(snapshot)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        var settings = try XCTUnwrap(object["settings"] as? [String: Any])
        settings.removeValue(forKey: "blurOnReminder")
        object["settings"] = settings
        let legacyData = try JSONSerialization.data(withJSONObject: object)
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try legacyData.write(to: fileURL)

        let restored = try SittingStore(fileURL: fileURL).load()
        XCTAssertFalse(restored.settings.blurOnReminder)
        XCTAssertEqual(restored.settings.reminderInterval, 25 * 60)
        XCTAssertEqual(restored.cycleSeconds, 100)
    }

    func testExtremeDurationIsRejectedWithoutOverwritingLocalData() throws {
        var snapshot = SittingSnapshot()
        snapshot.cycleSeconds = 1e300
        let data = try JSONEncoder().encode(snapshot)
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: fileURL)

        XCTAssertThrowsError(try SittingStore(fileURL: fileURL).load())
        XCTAssertEqual(try Data(contentsOf: fileURL), data)
    }

    func testInvalidStatsCannotBeSaved() {
        var snapshot = SittingSnapshot()
        snapshot.dailyStats["2026-11-07"] = SittingDailyStats(
            dayKey: "2026-11-07", presentSeconds: -1, manualRestCount: 0)

        XCTAssertThrowsError(try SittingStore(fileURL: fileURL).save(snapshot))
        XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL.path))
    }

    func testSaveTightensExistingDirectoryPermissions() throws {
        let parent = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: parent.path)

        try SittingStore(fileURL: fileURL).save(SittingSnapshot())

        let attributes = try FileManager.default.attributesOfItem(atPath: parent.path)
        XCTAssertEqual(attributes[.posixPermissions] as? Int, 0o700)
    }

    func testSaveReportsDirectoryCreationFailure() throws {
        let blockedParent = directory.appendingPathComponent("blocked")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("file".utf8).write(to: blockedParent)
        let store = SittingStore(fileURL: blockedParent.appendingPathComponent("sitting.json"))

        XCTAssertThrowsError(try store.save(SittingSnapshot()))
    }
}
