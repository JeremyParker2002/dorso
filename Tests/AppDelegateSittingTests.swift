import Foundation
import XCTest

@testable import DorsoCore

@MainActor
final class AppDelegateSittingTests: XCTestCase {
    func testSwitchingToAirPodsPausesSittingWithoutResettingCycle() async {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("AppDelegateSittingTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let app = AppDelegate(
            userDefaults: .makeTestSuite(),
            sittingStore: SittingStore(fileURL: directory.appendingPathComponent("sitting.json"))
        )
        app.syncDetectorToStateOverride = {}
        app.beginMonitoringSessionHandler = {}
        app.sittingContextOverride = { [weak app] in
            SittingContext(
                cameraTrackingActive: app?.activeTrackingSource == .camera,
                screenActive: true,
                cameraAuthorized: true)
        }
        app.cameraCalibration = CameraCalibrationData(
            goodPostureY: 0.6, badPostureY: 0.4, neutralY: 0.5,
            postureRange: 0.2, cameraID: "camera")
        app.airPodsCalibration = AirPodsCalibrationData(pitch: 0.1, roll: 0.1, yaw: 0.1)
        app.state = .monitoring
        app.sittingState.context = SittingContext(
            cameraTrackingActive: true, screenActive: true, cameraAuthorized: true)
        app.sittingState.presence = .present
        app.sittingState.snapshot.cycleSeconds = 2700
        app.sittingState.snapshot.reminderDue = true
        app.sittingState.lastTime = SittingTime(uptime: 100, date: Date())

        await app.switchTrackingSource(to: .airpods)

        XCTAssertEqual(app.activeTrackingSource, .airpods)
        XCTAssertFalse(app.sittingState.context.canCount)
        XCTAssertEqual(app.sittingState.presence, .unknown)
        XCTAssertTrue(app.sittingState.snapshot.reminderDue)
        XCTAssertEqual(app.currentSittingDisplayState().statusLocalizationKey, "sitting.menu.status.paused")
        app.sendSittingAction(.tick(SittingTime(uptime: 110, date: Date().addingTimeInterval(10))))
        XCTAssertEqual(app.sittingState.snapshot.cycleSeconds, 2700)
    }

    func testStartingSittingTimerTwiceKeepsOneTimer() {
        let app = AppDelegate(userDefaults: .makeTestSuite())
        app.startSittingTimer()
        let firstTimer = app.sittingTimer
        app.startSittingTimer()
        XCTAssertTrue(firstTimer === app.sittingTimer)
        app.stopSittingTimer()
        XCTAssertNil(app.sittingTimer)
    }

    func testVisibleSittingReminderContributesToScreenBlur() {
        let app = AppDelegate(userDefaults: .makeTestSuite())
        app.sittingState.context = SittingContext(
            cameraTrackingActive: true, screenActive: true, cameraAuthorized: true)
        app.sittingState.snapshot.settings.blurOnReminder = true
        app.sittingState.reminderVisible = true

        app.updateBlur()
        XCTAssertEqual(app.targetBlurRadius, 64)

        app.sittingState.reminderVisible = false
        app.updateBlur()
        XCTAssertEqual(app.targetBlurRadius, 0)
    }

    func testStorageFailureClearsVisibleReminderAndBlur() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("AppDelegateSittingTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let blockedParent = directory.appendingPathComponent("blocked")
        try Data("file".utf8).write(to: blockedParent)

        let app = AppDelegate(
            userDefaults: .makeTestSuite(),
            sittingStore: SittingStore(fileURL: blockedParent.appendingPathComponent("sitting.json"))
        )
        app.sittingStorageErrorShown = true
        app.sittingState.context = SittingContext(
            cameraTrackingActive: true, screenActive: true, cameraAuthorized: true)
        app.sittingState.presence = .present
        app.sittingState.snapshot.settings.blurOnReminder = true
        app.sittingState.snapshot.reminderDue = true
        app.sittingState.reminderVisible = true
        app.currentBlurRadius = 32
        app.targetBlurRadius = 64
        XCTAssertTrue(app.sittingState.isReminderBlurActive)

        var settings = app.sittingSettings
        settings.soundEnabled = false
        app.sendSittingAction(
            .settingsChanged(
                settings,
                SittingTime(uptime: ProcessInfo.processInfo.systemUptime, date: Date())
            ))

        XCTAssertFalse(app.sittingStorageAvailable)
        XCTAssertFalse(app.sittingState.snapshot.settings.isEnabled)
        XCTAssertFalse(app.sittingState.reminderVisible)
        XCTAssertFalse(app.sittingState.isReminderBlurActive)
        XCTAssertEqual(app.currentBlurRadius, 0)
        app.updateBlur()
        XCTAssertEqual(app.targetBlurRadius, 0)
    }

    func testScreenLockCallbackPausesSittingBeforeTrackingTransitionRuns() {
        let app = AppDelegate(userDefaults: .makeTestSuite())
        app.configureScreenLockCallbacks()

        app.screenLockObserver.onScreenLocked?()

        XCTAssertFalse(app.sittingScreenActive)
        XCTAssertFalse(app.sittingState.context.screenActive)
    }

    func testReenablingDiscardsEarlierPresenceObservations() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("AppDelegateSittingTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }

        let app = AppDelegate(
            userDefaults: .makeTestSuite(),
            sittingStore: SittingStore(fileURL: directory.appendingPathComponent("sitting.json"))
        )
        _ = app.presenceDetector.observe(detected: true, uptime: 0, awayThreshold: 3)
        _ = app.presenceDetector.observe(detected: true, uptime: 1, awayThreshold: 3)
        app.sittingState.presence = .present

        var settings = app.sittingSettings
        settings.isEnabled = false
        app.updateSittingSettings(settings)
        XCTAssertEqual(app.presenceDetector.state, .unknown)

        settings.isEnabled = true
        app.updateSittingSettings(settings)
        XCTAssertEqual(app.sittingState.presence, .unknown)
        XCTAssertNil(app.presenceDetector.observe(detected: true, uptime: 100, awayThreshold: 3))
        XCTAssertEqual(
            app.presenceDetector.observe(detected: true, uptime: 101, awayThreshold: 3), .present)
    }

    func testDelayedVisionObservationStillPausesAfterTimerAdvanced() {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("AppDelegateSittingTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let app = AppDelegate(
            userDefaults: .makeTestSuite(),
            sittingStore: SittingStore(fileURL: directory.appendingPathComponent("sitting.json"))
        )
        let context = SittingContext(
            cameraTrackingActive: true, screenActive: true, cameraAuthorized: true)
        app.sittingContextOverride = { context }
        app.sittingState.context = context

        let now = ProcessInfo.processInfo.systemUptime
        _ = app.presenceDetector.observe(detected: true, uptime: now - 1.5, awayThreshold: 3)
        _ = app.presenceDetector.observe(detected: true, uptime: now - 0.5, awayThreshold: 3)
        app.sittingState.presence = .present
        app.sittingState.lastTime = SittingTime(uptime: now - 0.2, date: Date())
        app.lastPresenceObservationUptime = now - 0.5

        app.handlePresenceObservation(detected: false, uptime: now - 0.4)

        XCTAssertEqual(app.sittingState.presence, .unknown)
        XCTAssertFalse(app.sittingState.isCounting)
    }

    func testEarlyTerminationCannotOverwriteSittingSnapshot() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("AppDelegateSittingTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = SittingStore(fileURL: directory.appendingPathComponent("sitting.json"))
        var snapshot = SittingSnapshot()
        snapshot.cycleSeconds = 42
        snapshot.reminderDue = true
        try store.save(snapshot)

        let app = AppDelegate(userDefaults: .makeTestSuite(), sittingStore: store)
        app.flushSittingSnapshot()
        XCTAssertEqual(try store.load(), snapshot)

        app.loadSittingSnapshot()
        app.sittingState.snapshot.cycleSeconds = 43
        app.flushSittingSnapshot()
        XCTAssertEqual(try store.load().cycleSeconds, 43)
    }

    func testStalledCameraObservationsCannotTriggerLongAwayReset() {
        let app = AppDelegate(userDefaults: .makeTestSuite())
        app.sittingState.context = SittingContext(
            cameraTrackingActive: true, screenActive: true, cameraAuthorized: true)
        app.sittingState.presence = .away
        app.sittingState.snapshot.cycleSeconds = 60
        app.sittingState.awaySinceUptime = 0
        app.sittingState.lastTime = SittingTime(uptime: 0, date: Date())
        app.lastPresenceObservationUptime = 0

        app.expireStalePresence(at: SittingTime(uptime: 3, date: Date()))
        XCTAssertEqual(app.sittingState.presence, .unknown)
        XCTAssertNil(app.sittingState.awaySinceUptime)
        XCTAssertNil(app.lastPresenceObservationUptime)

        _ = SittingFeature.reduce(
            state: &app.sittingState,
            action: .tick(SittingTime(uptime: 30 * 60 + 3, date: Date())))
        XCTAssertEqual(app.sittingState.snapshot.cycleSeconds, 60)
    }

    func testWallClockGapInvalidatesPresenceAfterSleep() {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("AppDelegateSittingTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let app = AppDelegate(
            userDefaults: .makeTestSuite(),
            sittingStore: SittingStore(fileURL: directory.appendingPathComponent("sitting.json"))
        )
        app.sittingState.context = SittingContext(
            cameraTrackingActive: true, screenActive: true, cameraAuthorized: true)
        app.sittingState.presence = .present
        app.lastPresenceObservationUptime = 100
        let observedAt = Date(timeIntervalSince1970: 1_783_353_600)
        app.lastPresenceObservationDate = observedAt
        app.sittingState.lastTime = SittingTime(uptime: 100, date: observedAt)

        app.expireStalePresence(at: SittingTime(uptime: 100.5, date: observedAt.addingTimeInterval(3600)))

        XCTAssertEqual(app.sittingState.presence, .unknown)
        XCTAssertNil(app.lastPresenceObservationUptime)
        XCTAssertNil(app.lastPresenceObservationDate)
    }
}
