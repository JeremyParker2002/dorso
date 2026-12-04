import XCTest

@testable import DorsoCore

final class SittingFeatureTests: XCTestCase {
    private let baseDate = Date(timeIntervalSince1970: 1_783_353_600)

    private func time(_ seconds: TimeInterval, base: Date? = nil) -> SittingTime {
        SittingTime(uptime: seconds, date: (base ?? baseDate).addingTimeInterval(seconds))
    }

    private func makeActiveState(settings: SittingSettings = SittingSettings()) -> SittingFeature.State {
        var state = SittingFeature.State(snapshot: SittingSnapshot(settings: settings))
        let context = SittingContext(cameraTrackingActive: true, screenActive: true, cameraAuthorized: true)
        _ = SittingFeature.reduce(state: &state, action: .contextChanged(context, time(0)))
        _ = SittingFeature.reduce(state: &state, action: .presenceChanged(.present, time(0)))
        return state
    }

    func testDailyPeriodsAndEventsFollowObservedPresence() {
        var state = makeActiveState()
        let key = DailyStats.dayKey(for: baseDate)
        for second in 1...10 {
            _ = SittingFeature.reduce(state: &state, action: .tick(time(TimeInterval(second))))
        }
        _ = SittingFeature.reduce(state: &state, action: .postureEvent(time(10)))
        _ = SittingFeature.reduce(state: &state, action: .blurEvent(time(10)))
        _ = SittingFeature.reduce(state: &state, action: .presenceChanged(.away, time(11)))
        for second in 12...17 {
            _ = SittingFeature.reduce(state: &state, action: .tick(time(TimeInterval(second))))
        }
        _ = SittingFeature.reduce(state: &state, action: .presenceChanged(.present, time(18)))
        _ = SittingFeature.reduce(state: &state, action: .tick(time(19)))

        let day = state.snapshot.dailyStats[key]
        XCTAssertEqual(day?.presentPeriods.count, 2)
        XCTAssertEqual(day?.presentPeriods.first?.seconds, 11)
        XCTAssertEqual(day?.presentPeriods.first?.postureEventCount, 1)
        XCTAssertEqual(day?.presentPeriods.first?.blurEventCount, 1)
        XCTAssertEqual(day?.awayPeriods.count, 1)
        XCTAssertEqual(day?.awayPeriods.first?.seconds, 7)
        XCTAssertEqual(day?.postureEventCount, 1)
        XCTAssertEqual(day?.blurEventCount, 1)
    }

    func testManualRestPeriodIsWrittenOnlyAfterValidEnd() {
        var state = makeActiveState()
        let key = DailyStats.dayKey(for: baseDate)
        _ = SittingFeature.reduce(state: &state, action: .tick(time(1)))
        _ = SittingFeature.reduce(state: &state, action: .startRest(time(1)))
        _ = SittingFeature.reduce(state: &state, action: .endRest(time(2)))
        XCTAssertTrue(state.snapshot.dailyStats[key]?.restPeriods.isEmpty ?? true)
        _ = SittingFeature.reduce(state: &state, action: .startRest(time(3)))
        _ = SittingFeature.reduce(state: &state, action: .endRest(time(65)))
        XCTAssertEqual(state.snapshot.dailyStats[key]?.restPeriods.map(\.seconds), [62])
    }

    func testFortyFiveMinuteBoundaryEmitsOneReminder() {
        var state = makeActiveState()
        for second in 1..<2700 {
            let effects = SittingFeature.reduce(state: &state, action: .tick(time(TimeInterval(second))))
            XCTAssertFalse(effects.contains(.showReminder))
        }
        XCTAssertEqual(state.snapshot.cycleSeconds, 2699)

        let due = SittingFeature.reduce(state: &state, action: .tick(time(2700)))
        XCTAssertTrue(due.contains(.showReminder))
        XCTAssertTrue(due.contains(.sendNotification))
        XCTAssertTrue(due.contains(.playSound))
        XCTAssertTrue(state.snapshot.reminderDue)
        XCTAssertFalse(SittingFeature.reduce(state: &state, action: .tick(time(2700))).contains(.showReminder))
        XCTAssertFalse(SittingFeature.reduce(state: &state, action: .tick(time(2701))).contains(.showReminder))
    }

    func testFirstMorningReminderSummarizesYesterdayOnceAcrossRestart() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!
        let morning = calendar.date(from: DateComponents(year: 2026, month: 11, day: 23, hour: 9))!
        let yesterday = DailyStats.dayKey(for: morning.addingTimeInterval(-86_400), calendar: calendar)
        let today = DailyStats.dayKey(for: morning, calendar: calendar)
        var settings = SittingSettings()
        settings.reminderInterval = 1
        var snapshot = SittingSnapshot(settings: settings)
        snapshot.dailyStats[yesterday] = SittingDailyStats(
            dayKey: yesterday, presentSeconds: 7_200, manualRestCount: 2,
            longestContinuousSeconds: 3_600, reminderCount: 3)
        var state = SittingFeature.State(snapshot: snapshot, calendar: calendar)
        let context = SittingContext(cameraTrackingActive: true, screenActive: true, cameraAuthorized: true)
        _ = SittingFeature.reduce(
            state: &state, action: .contextChanged(context, SittingTime(uptime: 0, date: morning)))
        _ = SittingFeature.reduce(
            state: &state, action: .presenceChanged(.present, SittingTime(uptime: 0, date: morning)))

        let first = SittingFeature.reduce(
            state: &state, action: .tick(SittingTime(uptime: 1, date: morning.addingTimeInterval(1))))
        XCTAssertEqual(first.first, .persist)
        XCTAssertTrue(first.contains(.showReminder))
        XCTAssertEqual(state.previousDaySummaryForCurrentReminder?.presentSeconds, 7_200)
        XCTAssertEqual(state.previousDaySummaryForCurrentReminder?.longestContinuousSeconds, 3_600)
        XCTAssertEqual(state.previousDaySummaryForCurrentReminder?.reminderCount, 3)
        XCTAssertEqual(state.snapshot.lastDailySummaryDayKey, today)
        XCTAssertEqual(state.snapshot.dailyStats[today]?.reminderCount, 1)

        var restored = SittingFeature.State(snapshot: state.snapshot, calendar: calendar)
        _ = SittingFeature.reduce(
            state: &restored,
            action: .contextChanged(context, SittingTime(uptime: 100, date: morning.addingTimeInterval(100))))
        _ = SittingFeature.reduce(
            state: &restored,
            action: .presenceChanged(.present, SittingTime(uptime: 101, date: morning.addingTimeInterval(101))))
        for second in 102...111 {
            _ = SittingFeature.reduce(
                state: &restored,
                action: .tick(
                    SittingTime(uptime: TimeInterval(second), date: morning.addingTimeInterval(TimeInterval(second)))))
        }
        XCTAssertTrue(restored.reminderVisible)
        XCTAssertNil(restored.previousDaySummaryForCurrentReminder)
        XCTAssertEqual(restored.snapshot.dailyStats[today]?.reminderCount, 2)
    }

    func testMorningSummaryKeepsMissingHistoricalReminderCountUnknown() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!
        let morning = calendar.date(from: DateComponents(year: 2026, month: 11, day: 23, hour: 9))!
        let yesterday = DailyStats.dayKey(for: morning.addingTimeInterval(-86_400), calendar: calendar)
        var settings = SittingSettings()
        settings.reminderInterval = 1
        var snapshot = SittingSnapshot(settings: settings)
        snapshot.dailyStats[yesterday] = SittingDailyStats(
            dayKey: yesterday, presentSeconds: 1_800,
            longestContinuousSeconds: 600, reminderCount: nil)
        var state = SittingFeature.State(snapshot: snapshot, calendar: calendar)
        let context = SittingContext(cameraTrackingActive: true, screenActive: true, cameraAuthorized: true)
        _ = SittingFeature.reduce(
            state: &state, action: .contextChanged(context, SittingTime(uptime: 0, date: morning)))
        _ = SittingFeature.reduce(
            state: &state, action: .presenceChanged(.present, SittingTime(uptime: 0, date: morning)))
        _ = SittingFeature.reduce(
            state: &state, action: .tick(SittingTime(uptime: 1, date: morning.addingTimeInterval(1))))
        XCTAssertEqual(state.previousDaySummaryForCurrentReminder?.presentSeconds, 1_800)
        XCTAssertNil(state.previousDaySummaryForCurrentReminder?.reminderCount)
        XCTAssertNil(state.snapshot.dailyStats[yesterday]?.reminderCount)
    }

    func testReminderDuePersistsBeforePresentingEvenWithinPeriodicSaveWindow() {
        var settings = SittingSettings()
        settings.reminderInterval = 2
        var state = makeActiveState(settings: settings)
        _ = SittingFeature.reduce(state: &state, action: .tick(time(1)))
        XCTAssertEqual(state.lastPersistedUptime, 1)

        let effects = SittingFeature.reduce(state: &state, action: .tick(time(2)))
        XCTAssertEqual(effects.first, .persist)
        XCTAssertTrue(effects.contains(.showReminder))
        XCTAssertTrue(state.snapshot.reminderDue)
    }

    func testContinuousPresenceResetsAfterAwayWhileCycleContinues() {
        var settings = SittingSettings()
        settings.reminderInterval = 5
        var state = makeActiveState(settings: settings)
        for second in 1...3 {
            _ = SittingFeature.reduce(state: &state, action: .tick(time(TimeInterval(second))))
        }
        _ = SittingFeature.reduce(state: &state, action: .presenceChanged(.away, time(4)))
        XCTAssertEqual(state.continuousPresenceSeconds, 0)
        _ = SittingFeature.reduce(state: &state, action: .presenceChanged(.present, time(10)))
        let due = SittingFeature.reduce(state: &state, action: .tick(time(11)))
        XCTAssertTrue(due.contains(.showReminder))
        XCTAssertEqual(state.snapshot.cycleSeconds, 5)
        XCTAssertEqual(state.displayState(at: time(11).date).continuousPresenceSeconds, 1)
        XCTAssertEqual(state.displayState(at: time(11).date).todayLongestContinuousSeconds, 4)
    }

    func testDismissedReminderReturnsAfterFiveMinutesOfEffectivePresence() {
        var settings = SittingSettings()
        settings.reminderInterval = 2
        var state = makeActiveState(settings: settings)
        _ = SittingFeature.reduce(state: &state, action: .tick(time(1)))
        _ = SittingFeature.reduce(state: &state, action: .tick(time(2)))
        _ = SittingFeature.reduce(state: &state, action: .dismissReminder(time(2)))
        _ = SittingFeature.reduce(state: &state, action: .presenceChanged(.away, time(3)))
        _ = SittingFeature.reduce(state: &state, action: .tick(time(100)))
        XCTAssertEqual(state.reminderFollowUpRemainingSeconds, 299)
        _ = SittingFeature.reduce(state: &state, action: .presenceChanged(.present, time(101)))
        XCTAssertFalse(state.reminderVisible)
        for second in 102...111 {
            _ = SittingFeature.reduce(state: &state, action: .tick(time(TimeInterval(second))))
        }
        XCTAssertTrue(state.reminderVisible)
        _ = SittingFeature.reduce(state: &state, action: .dismissReminder(time(111)))
        for second in 112...410 {
            let effects = SittingFeature.reduce(state: &state, action: .tick(time(TimeInterval(second))))
            XCTAssertFalse(effects.contains(.showReminder))
        }
        let repeated = SittingFeature.reduce(state: &state, action: .tick(time(411)))
        XCTAssertTrue(repeated.contains(.showReminder))
        XCTAssertTrue(repeated.contains(.playSound))
    }

    func testLongAwayResetPersistsImmediately() {
        var settings = SittingSettings()
        settings.longAwayResetInterval = 10
        var state = makeActiveState(settings: settings)
        _ = SittingFeature.reduce(state: &state, action: .tick(time(1)))
        _ = SittingFeature.reduce(state: &state, action: .presenceChanged(.away, time(2)))

        let effects = SittingFeature.reduce(state: &state, action: .tick(time(12)))
        XCTAssertEqual(effects.first, .persist)
        XCTAssertEqual(state.snapshot.cycleSeconds, 0)
    }

    func testChangingAwayResetIntervalAppliesToCurrentAbsence() {
        var originalSettings = SittingSettings()
        originalSettings.longAwayResetInterval = 30 * 60
        var state = makeActiveState(settings: originalSettings)
        _ = SittingFeature.reduce(state: &state, action: .tick(time(1)))
        _ = SittingFeature.reduce(state: &state, action: .presenceChanged(.away, time(2)))
        _ = SittingFeature.reduce(state: &state, action: .tick(time(602)))
        XCTAssertEqual(state.snapshot.cycleSeconds, 2)

        var settings = state.snapshot.settings
        settings.longAwayResetInterval = 10 * 60
        let changed = SittingFeature.reduce(state: &state, action: .settingsChanged(settings, time(602)))
        XCTAssertEqual(changed.first, .persist)
        XCTAssertEqual(state.snapshot.cycleSeconds, 0)
        XCTAssertEqual(state.displayState(at: time(602).date).todaySeconds, 2)
    }

    func testAwayPausesThenThirtyMinutesResetsWithoutRestCount() {
        var state = makeActiveState()
        for second in 1...10 {
            _ = SittingFeature.reduce(state: &state, action: .tick(time(TimeInterval(second))))
        }
        _ = SittingFeature.reduce(state: &state, action: .presenceChanged(.away, time(11)))
        XCTAssertEqual(state.snapshot.cycleSeconds, 11)
        _ = SittingFeature.reduce(state: &state, action: .tick(time(100)))
        XCTAssertEqual(state.snapshot.cycleSeconds, 11)
        _ = SittingFeature.reduce(state: &state, action: .presenceChanged(.present, time(101)))
        for second in 102...106 {
            _ = SittingFeature.reduce(state: &state, action: .tick(time(TimeInterval(second))))
        }
        XCTAssertEqual(state.snapshot.cycleSeconds, 16)

        _ = SittingFeature.reduce(state: &state, action: .presenceChanged(.away, time(107)))
        _ = SittingFeature.reduce(state: &state, action: .tick(time(1907)))
        XCTAssertEqual(state.snapshot.cycleSeconds, 0)
        XCTAssertEqual(state.displayState(at: time(1907).date).todayRestCount, 0)
    }

    func testShortLockAfterAwayPreservesCycleUntilPresenceReturns() {
        var state = makeActiveState()
        for second in 1...10 {
            _ = SittingFeature.reduce(state: &state, action: .tick(time(TimeInterval(second))))
        }
        _ = SittingFeature.reduce(state: &state, action: .presenceChanged(.away, time(11)))
        let locked = SittingContext(cameraTrackingActive: true, screenActive: false, cameraAuthorized: true)
        _ = SittingFeature.reduce(state: &state, action: .contextChanged(locked, time(12)))
        _ = SittingFeature.reduce(state: &state, action: .tick(time(100)))

        XCTAssertEqual(state.snapshot.cycleSeconds, 11)
        XCTAssertEqual(state.displayState(at: time(100).date).todayRestCount, 0)

        let unlocked = SittingContext(cameraTrackingActive: true, screenActive: true, cameraAuthorized: true)
        _ = SittingFeature.reduce(state: &state, action: .contextChanged(unlocked, time(101)))
        XCTAssertEqual(state.presence, .unknown)
        _ = SittingFeature.reduce(state: &state, action: .presenceChanged(.present, time(103)))
        _ = SittingFeature.reduce(state: &state, action: .tick(time(104)))
        XCTAssertEqual(state.snapshot.cycleSeconds, 12)
    }

    func testLongLockResetsCycleWithoutChangingDailyTime() {
        var state = makeActiveState()
        _ = SittingFeature.reduce(state: &state, action: .tick(time(1)))
        let locked = SittingContext(cameraTrackingActive: true, screenActive: false, cameraAuthorized: true)
        _ = SittingFeature.reduce(state: &state, action: .contextChanged(locked, time(2)))
        let dailySeconds = state.displayState(at: time(2).date).todaySeconds

        let unlocked = SittingContext(cameraTrackingActive: true, screenActive: true, cameraAuthorized: true)
        let resumed = SittingFeature.reduce(state: &state, action: .contextChanged(unlocked, time(1802)))
        XCTAssertEqual(resumed.first, .persist)
        XCTAssertEqual(state.snapshot.cycleSeconds, 0)
        XCTAssertEqual(state.displayState(at: time(1802).date).todaySeconds, dailySeconds)
        XCTAssertEqual(state.displayState(at: time(1802).date).todayRestCount, 0)
    }

    func testLegacyCrossDayCycleResetsWithoutErasingDailyStats() {
        var snapshot = SittingSnapshot()
        snapshot.cycleSeconds = 900
        snapshot.snoozeRemainingSeconds = 300
        let today = DailyStats.dayKey(for: time(0).date, calendar: .current)
        let yesterday = DailyStats.dayKey(for: time(0).date.addingTimeInterval(-86_400), calendar: .current)
        snapshot.dailyStats[today] = SittingDailyStats(dayKey: today, presentSeconds: 500)
        snapshot.dailyStats[yesterday] = SittingDailyStats(dayKey: yesterday, presentSeconds: 400)
        var state = SittingFeature.State(snapshot: snapshot)

        let context = SittingContext(cameraTrackingActive: true, screenActive: true, cameraAuthorized: true)
        let resumed = SittingFeature.reduce(state: &state, action: .contextChanged(context, time(0)))
        XCTAssertEqual(resumed.first, .persist)
        XCTAssertEqual(state.snapshot.cycleSeconds, 0)
        XCTAssertNil(state.snapshot.snoozeRemainingSeconds)
        XCTAssertEqual(state.snapshot.dailyStats[today]?.presentSeconds, 500)
        XCTAssertEqual(state.snapshot.dailyStats[yesterday]?.presentSeconds, 400)
    }

    func testSnoozeConsumesOnlyPresentTimeAndConfirmRestIsIdempotent() {
        var settings = SittingSettings()
        settings.reminderInterval = 2
        var state = makeActiveState(settings: settings)
        _ = SittingFeature.reduce(state: &state, action: .tick(time(1)))
        _ = SittingFeature.reduce(state: &state, action: .tick(time(2)))
        XCTAssertTrue(state.snapshot.reminderDue)
        let snoozed = SittingFeature.reduce(state: &state, action: .snooze(5, time(2)))
        XCTAssertTrue(snoozed.contains(.cancelNotification))
        XCTAssertEqual(state.snapshot.snoozeRemainingSeconds, 5)
        _ = SittingFeature.reduce(state: &state, action: .presenceChanged(.away, time(3)))
        _ = SittingFeature.reduce(state: &state, action: .tick(time(100)))
        XCTAssertEqual(state.snapshot.snoozeRemainingSeconds, 4)
        _ = SittingFeature.reduce(state: &state, action: .presenceChanged(.present, time(101)))
        for second in 102...104 {
            _ = SittingFeature.reduce(state: &state, action: .tick(time(TimeInterval(second))))
        }
        let effects = SittingFeature.reduce(state: &state, action: .tick(time(105)))
        XCTAssertFalse(effects.contains(.showReminder))
        XCTAssertTrue(state.snapshot.reminderDue)
        for second in 106...110 {
            _ = SittingFeature.reduce(state: &state, action: .tick(time(TimeInterval(second))))
        }
        let presented = SittingFeature.reduce(state: &state, action: .tick(time(111)))
        XCTAssertTrue(presented.contains(.showReminder))
        XCTAssertTrue(presented.contains(.sendNotification))

        let started = SittingFeature.reduce(state: &state, action: .startRest(time(111)))
        XCTAssertTrue(started.contains(.cancelNotification))
        XCTAssertTrue(state.snapshot.isResting)
        XCTAssertEqual(state.displayState(at: time(111).date).todayRestCount, 0)
        let pausedSeconds = state.snapshot.cycleSeconds
        _ = SittingFeature.reduce(state: &state, action: .tick(time(112)))
        XCTAssertEqual(state.snapshot.cycleSeconds, pausedSeconds)
        _ = SittingFeature.reduce(state: &state, action: .endRest(time(172)))
        _ = SittingFeature.reduce(state: &state, action: .endRest(time(172)))
        XCTAssertEqual(state.snapshot.cycleSeconds, 0)
        XCTAssertFalse(state.snapshot.isResting)
        XCTAssertEqual(state.snapshot.reminderAnnounced, false)
        XCTAssertEqual(state.displayState(at: time(172).date).todayRestCount, 1)
    }

    func testImmediateEndRestPreservesDueCycleAndDoesNotCount() {
        var settings = SittingSettings()
        settings.reminderInterval = 2
        var state = makeActiveState(settings: settings)
        _ = SittingFeature.reduce(state: &state, action: .tick(time(1)))
        _ = SittingFeature.reduce(state: &state, action: .tick(time(2)))
        let cycle = state.snapshot.cycleSeconds

        let started = SittingFeature.reduce(state: &state, action: .startRest(time(2)))
        XCTAssertTrue(started.contains(.cancelNotification))
        XCTAssertTrue(state.snapshot.reminderDue)
        let ended = SittingFeature.reduce(state: &state, action: .endRest(time(3)))

        XCTAssertFalse(state.snapshot.isResting)
        XCTAssertEqual(state.snapshot.cycleSeconds, cycle)
        XCTAssertEqual(state.displayState(at: time(3).date).todayRestCount, 0)
        XCTAssertTrue(state.snapshot.reminderDue)
        XCTAssertFalse(ended.contains(.showReminder))
        for second in 4...12 {
            XCTAssertFalse(
                SittingFeature.reduce(state: &state, action: .tick(time(TimeInterval(second))))
                    .contains(.showReminder))
        }
        XCTAssertTrue(SittingFeature.reduce(state: &state, action: .tick(time(13))).contains(.showReminder))
    }

    func testShortRestAfterRestartKeepsSnooze() {
        var settings = SittingSettings()
        settings.reminderInterval = 2
        var state = makeActiveState(settings: settings)
        _ = SittingFeature.reduce(state: &state, action: .tick(time(1)))
        _ = SittingFeature.reduce(state: &state, action: .tick(time(2)))
        _ = SittingFeature.reduce(state: &state, action: .snooze(300, time(2)))
        _ = SittingFeature.reduce(state: &state, action: .startRest(time(2)))

        var restored = SittingFeature.State(snapshot: state.snapshot)
        _ = SittingFeature.reduce(state: &restored, action: .endRest(time(3)))
        XCTAssertFalse(restored.snapshot.isResting)
        XCTAssertEqual(restored.snapshot.cycleSeconds, 2)
        XCTAssertEqual(restored.snapshot.snoozeRemainingSeconds, 300)
        XCTAssertEqual(restored.displayState(at: time(3).date).todayRestCount, 0)
    }

    func testDisablingReminderCancelsNotificationButDismissalKeepsIt() {
        var settings = SittingSettings()
        settings.reminderInterval = 1
        var state = makeActiveState(settings: settings)
        _ = SittingFeature.reduce(state: &state, action: .tick(time(1)))

        let dismissed = SittingFeature.reduce(state: &state, action: .dismissReminder(time(1)))
        XCTAssertFalse(dismissed.contains(.cancelNotification))

        settings.isEnabled = false
        let disabled = SittingFeature.reduce(state: &state, action: .settingsChanged(settings, time(2)))
        XCTAssertTrue(disabled.contains(.cancelNotification))
        XCTAssertTrue(state.snapshot.reminderDue)
    }

    func testRestStaysPausedAcrossRestartUntilManuallyEnded() {
        var state = makeActiveState()
        _ = SittingFeature.reduce(state: &state, action: .tick(time(1)))
        _ = SittingFeature.reduce(state: &state, action: .startRest(time(1)))
        let saved = state.snapshot

        var restored = SittingFeature.State(snapshot: saved)
        let context = SittingContext(cameraTrackingActive: true, screenActive: true, cameraAuthorized: true)
        _ = SittingFeature.reduce(state: &restored, action: .contextChanged(context, time(100)))
        _ = SittingFeature.reduce(state: &restored, action: .presenceChanged(.present, time(100)))
        _ = SittingFeature.reduce(state: &restored, action: .tick(time(101)))
        XCTAssertEqual(restored.snapshot.cycleSeconds, saved.cycleSeconds)
        XCTAssertEqual(restored.displayState(at: time(101).date).todayRestCount, 0)
        XCTAssertEqual(restored.displayState(at: time(101).date).statusLocalizationKey, "sitting.menu.status.resting")

        _ = SittingFeature.reduce(state: &restored, action: .endRest(time(101)))
        XCTAssertEqual(restored.snapshot.cycleSeconds, 0)
        XCTAssertEqual(restored.displayState(at: time(101).date).todayRestCount, 1)
        _ = SittingFeature.reduce(state: &restored, action: .tick(time(102)))
        XCTAssertEqual(restored.snapshot.cycleSeconds, 1)
    }

    func testFiveMinuteRestGoalSurvivesRestartWithoutEndingRest() {
        var state = makeActiveState()
        _ = SittingFeature.reduce(state: &state, action: .startRest(time(1)))
        XCTAssertEqual(state.displayState(at: time(1).date).restTargetRemainingSeconds, 300)

        let restored = SittingFeature.State(snapshot: state.snapshot)
        XCTAssertEqual(restored.displayState(at: time(300).date).restTargetRemainingSeconds, 1)
        XCTAssertEqual(restored.displayState(at: time(301).date).restTargetRemainingSeconds, 0)
        XCTAssertTrue(restored.snapshot.isResting)
        XCTAssertEqual(restored.displayState(at: time(301).date).todayRestCount, 0)
    }

    func testRestPromptAfterFiveMinutesOfContinuedPresence() {
        var state = makeActiveState()
        _ = SittingFeature.reduce(state: &state, action: .startRest(time(1)))
        let cycle = state.snapshot.cycleSeconds
        XCTAssertFalse(
            SittingFeature.reduce(state: &state, action: .tick(time(300))).contains(.showRestPrompt(.stillPresent)))
        let due = SittingFeature.reduce(state: &state, action: .tick(time(301)))
        XCTAssertTrue(due.contains(.showRestPrompt(.stillPresent)))
        XCTAssertTrue(due.contains(.playSound))
        XCTAssertEqual(state.snapshot.cycleSeconds, cycle)
        XCTAssertFalse(SittingFeature.reduce(state: &state, action: .tick(time(302))).contains(.playSound))

        let continued = SittingFeature.reduce(state: &state, action: .dismissRestPrompt(time(302)))
        XCTAssertTrue(continued.contains(.hideRestPrompt))
        XCTAssertFalse(
            SittingFeature.reduce(state: &state, action: .tick(time(601))).contains(.showRestPrompt(.stillPresent)))
        XCTAssertTrue(
            SittingFeature.reduce(state: &state, action: .tick(time(602))).contains(.showRestPrompt(.stillPresent)))

        let ended = SittingFeature.reduce(state: &state, action: .endRest(time(602)))
        XCTAssertTrue(ended.contains(.hideRestPrompt))
        XCTAssertFalse(state.snapshot.isResting)
        XCTAssertEqual(state.displayState(at: time(602).date).todayRestCount, 1)
    }

    func testRestPromptWhenReturningAfterShortConfirmedAway() {
        var state = makeActiveState()
        _ = SittingFeature.reduce(state: &state, action: .startRest(time(1)))
        _ = SittingFeature.reduce(state: &state, action: .presenceChanged(.away, time(10)))
        let returned = SittingFeature.reduce(state: &state, action: .presenceChanged(.present, time(20)))
        XCTAssertFalse(returned.contains(.showRestPrompt(.returned)))
        XCTAssertFalse(
            SittingFeature.reduce(state: &state, action: .tick(time(79))).contains(.showRestPrompt(.returned)))
        let confirmed = SittingFeature.reduce(state: &state, action: .tick(time(80)))
        XCTAssertTrue(confirmed.contains(.showRestPrompt(.returned)))
        XCTAssertTrue(confirmed.contains(.playSound))
        XCTAssertFalse(returned.contains(.sendNotification))

        _ = SittingFeature.reduce(state: &state, action: .dismissRestPrompt(time(81)))
        XCTAssertFalse(
            SittingFeature.reduce(state: &state, action: .tick(time(82))).contains(.showRestPrompt(.returned)))
        _ = SittingFeature.reduce(state: &state, action: .presenceChanged(.away, time(83)))
        XCTAssertFalse(
            SittingFeature.reduce(state: &state, action: .presenceChanged(.present, time(84)))
                .contains(.showRestPrompt(.returned)))
        XCTAssertTrue(
            SittingFeature.reduce(state: &state, action: .tick(time(144)))
                .contains(.showRestPrompt(.returned)))
    }

    func testRestAutoEndsAfterOneMinuteAwayAndCountsFromReturn() {
        var state = makeActiveState()
        _ = SittingFeature.reduce(state: &state, action: .tick(time(1)))
        _ = SittingFeature.reduce(state: &state, action: .startRest(time(1)))
        _ = SittingFeature.reduce(state: &state, action: .presenceChanged(.away, time(10)))
        _ = SittingFeature.reduce(state: &state, action: .tick(time(69)))

        let returned = SittingFeature.reduce(state: &state, action: .presenceChanged(.present, time(70)))
        XCTAssertFalse(returned.contains(.showRestPrompt(.returned)))
        XCTAssertFalse(returned.contains(.playSound))
        XCTAssertTrue(state.snapshot.isResting)
        XCTAssertFalse(
            SittingFeature.reduce(state: &state, action: .tick(time(129))).contains(.showRestPrompt(.returned)))
        let confirmed = SittingFeature.reduce(state: &state, action: .tick(time(130)))
        XCTAssertEqual(confirmed.first, .persist)
        XCTAssertFalse(confirmed.contains(.showRestPrompt(.returned)))
        XCTAssertFalse(state.snapshot.isResting)
        XCTAssertEqual(state.snapshot.cycleSeconds, 0)
        XCTAssertEqual(state.displayState(at: time(130).date).todayRestCount, 1)

        _ = SittingFeature.reduce(state: &state, action: .tick(time(131)))
        XCTAssertEqual(state.snapshot.cycleSeconds, 1)
    }

    func testPassingCameraDuringRestDoesNotPromptOrAutoEnd() {
        var state = makeActiveState()
        _ = SittingFeature.reduce(state: &state, action: .startRest(time(1)))
        _ = SittingFeature.reduce(state: &state, action: .presenceChanged(.away, time(10)))
        let passedBy = SittingFeature.reduce(state: &state, action: .presenceChanged(.present, time(70)))
        XCTAssertFalse(passedBy.contains(.showRestPrompt(.returned)))
        XCTAssertFalse(
            SittingFeature.reduce(state: &state, action: .tick(time(100)))
                .contains(.showRestPrompt(.returned)))
        let leftFrame = SittingFeature.reduce(state: &state, action: .presenceChanged(.unknown, time(101)))
        let later = SittingFeature.reduce(state: &state, action: .tick(time(130)))

        XCTAssertFalse(leftFrame.contains(.showRestPrompt(.returned)))
        XCTAssertFalse(later.contains(.showRestPrompt(.returned)))
        XCTAssertTrue(state.snapshot.isResting)
        XCTAssertEqual(state.displayState(at: time(130).date).todayRestCount, 0)
    }

    func testRestPromptHidesWhenConfirmedPresenceIsLost() {
        var state = makeActiveState()
        _ = SittingFeature.reduce(state: &state, action: .startRest(time(1)))
        _ = SittingFeature.reduce(state: &state, action: .presenceChanged(.away, time(10)))
        _ = SittingFeature.reduce(state: &state, action: .presenceChanged(.present, time(20)))
        XCTAssertTrue(
            SittingFeature.reduce(state: &state, action: .tick(time(80)))
                .contains(.showRestPrompt(.returned)))
        let lost = SittingFeature.reduce(state: &state, action: .presenceChanged(.unknown, time(81)))
        XCTAssertTrue(lost.contains(.hideRestPrompt))
        XCTAssertFalse(state.restPromptVisible)
        XCTAssertTrue(state.snapshot.isResting)
    }

    func testStableCameraReturnCanAutoEndRest() {
        var detector = PresenceDetector()
        _ = detector.observe(detected: true, uptime: 0, awayThreshold: 3)
        _ = detector.observe(detected: true, uptime: 1, awayThreshold: 3)
        for second in 2...5 {
            _ = detector.observe(detected: false, uptime: TimeInterval(second), awayThreshold: 3)
        }
        XCTAssertEqual(detector.state, .away)

        var state = makeActiveState()
        _ = SittingFeature.reduce(state: &state, action: .presenceChanged(.away, time(5)))
        _ = SittingFeature.reduce(state: &state, action: .startRest(time(5)))
        for second in 6...65 {
            XCTAssertNil(
                detector.observe(detected: false, uptime: TimeInterval(second), awayThreshold: 3))
        }
        XCTAssertNil(detector.observe(detected: true, uptime: 65.2, awayThreshold: 3))
        XCTAssertEqual(detector.state, .away)
        let returnedPresence = detector.observe(detected: true, uptime: 66.2, awayThreshold: 3)
        XCTAssertEqual(returnedPresence, .present)

        let effects = SittingFeature.reduce(state: &state, action: .presenceChanged(.present, time(66.2)))
        XCTAssertFalse(effects.contains(.showRestPrompt(.returned)))
        XCTAssertTrue(state.snapshot.isResting)
        for second in 67...126 {
            XCTAssertNil(detector.observe(detected: true, uptime: TimeInterval(second) + 0.2, awayThreshold: 3))
            _ = SittingFeature.reduce(state: &state, action: .tick(time(TimeInterval(second) + 0.2)))
        }
        XCTAssertFalse(state.snapshot.isResting)
        XCTAssertEqual(state.snapshot.cycleSeconds, 0)
    }

    func testRestAutoEndRequiresFullMinuteAfterRestStarts() {
        var state = makeActiveState()
        _ = SittingFeature.reduce(state: &state, action: .presenceChanged(.away, time(1)))
        _ = SittingFeature.reduce(state: &state, action: .startRest(time(50)))

        let returned = SittingFeature.reduce(state: &state, action: .presenceChanged(.present, time(60)))
        XCTAssertFalse(returned.contains(.showRestPrompt(.returned)))
        XCTAssertTrue(
            SittingFeature.reduce(state: &state, action: .tick(time(120))).contains(.showRestPrompt(.returned)))
        XCTAssertTrue(state.snapshot.isResting)
        XCTAssertEqual(state.displayState(at: time(60).date).todayRestCount, 0)
    }

    func testUnknownPresenceBreaksRestAwayObservation() {
        var state = makeActiveState()
        _ = SittingFeature.reduce(state: &state, action: .startRest(time(1)))
        _ = SittingFeature.reduce(state: &state, action: .presenceChanged(.away, time(10)))
        _ = SittingFeature.reduce(state: &state, action: .presenceChanged(.unknown, time(50)))

        let returned = SittingFeature.reduce(state: &state, action: .presenceChanged(.present, time(80)))
        XCTAssertFalse(returned.contains(.showRestPrompt(.returned)))
        XCTAssertTrue(
            SittingFeature.reduce(state: &state, action: .tick(time(140))).contains(.showRestPrompt(.returned)))
        XCTAssertTrue(state.snapshot.isResting)
        XCTAssertEqual(state.displayState(at: time(80).date).todayRestCount, 0)
    }

    func testRestPromptDoesNotUseUnobservedTimeOrPauseTransitions() {
        var state = makeActiveState()
        _ = SittingFeature.reduce(state: &state, action: .startRest(time(1)))
        let locked = SittingContext(cameraTrackingActive: true, screenActive: false, cameraAuthorized: true)
        _ = SittingFeature.reduce(state: &state, action: .contextChanged(locked, time(100)))
        _ = SittingFeature.reduce(
            state: &state,
            action: .contextChanged(
                SittingContext(
                    cameraTrackingActive: true, screenActive: true, cameraAuthorized: true), time(500)))
        XCTAssertFalse(
            SittingFeature.reduce(state: &state, action: .presenceChanged(.present, time(501)))
                .contains(.showRestPrompt(.stillPresent)))
        XCTAssertFalse(
            SittingFeature.reduce(state: &state, action: .tick(time(800))).contains(.showRestPrompt(.stillPresent)))

        _ = SittingFeature.reduce(state: &state, action: .tick(time(801)))
        XCTAssertTrue(state.restPromptVisible)
        let hidden = SittingFeature.reduce(state: &state, action: .presenceChanged(.away, time(802)))
        XCTAssertTrue(hidden.contains(.hideRestPrompt))
    }

    func testDisablingSystemNotificationsCancelsOutstandingNotification() {
        var settings = SittingSettings()
        settings.reminderInterval = 1
        var state = makeActiveState(settings: settings)
        _ = SittingFeature.reduce(state: &state, action: .tick(time(1)))

        settings.notificationsEnabled = false
        let effects = SittingFeature.reduce(state: &state, action: .settingsChanged(settings, time(2)))
        XCTAssertTrue(effects.contains(.cancelNotification))
        XCTAssertTrue(state.snapshot.reminderDue)
    }

    func testReminderWorksWithPanelAndSoundWhenSystemNotificationsAreOff() {
        var settings = SittingSettings()
        settings.reminderInterval = 1
        settings.notificationsEnabled = false
        var state = makeActiveState(settings: settings)

        let effects = SittingFeature.reduce(state: &state, action: .tick(time(1)))

        XCTAssertTrue(effects.contains(.showReminder))
        XCTAssertTrue(effects.contains(.playSound))
        XCTAssertFalse(effects.contains(.sendNotification))
        XCTAssertTrue(state.snapshot.reminderDue)
    }

    func testChangingReminderIntervalClearsOldSnoozeWithoutLosingCycle() {
        var settings = SittingSettings()
        settings.reminderInterval = 2
        var state = makeActiveState(settings: settings)
        _ = SittingFeature.reduce(state: &state, action: .tick(time(1)))
        _ = SittingFeature.reduce(state: &state, action: .tick(time(2)))
        _ = SittingFeature.reduce(state: &state, action: .snooze(300, time(2)))
        XCTAssertEqual(state.snapshot.snoozeRemainingSeconds, 300)

        settings.reminderInterval = 45 * 60
        let changed = SittingFeature.reduce(state: &state, action: .settingsChanged(settings, time(2)))
        XCTAssertEqual(changed.first, .persist)
        XCTAssertNil(state.snapshot.snoozeRemainingSeconds)
        XCTAssertFalse(state.snapshot.reminderDue)
        XCTAssertEqual(state.snapshot.cycleSeconds, 2)
        XCTAssertEqual(state.displayState(at: time(2).date).secondsUntilReminder, 2698)
    }

    func testDismissalAndAwayPreserveDueReminder() {
        var settings = SittingSettings()
        settings.reminderInterval = 1
        var state = makeActiveState(settings: settings)
        _ = SittingFeature.reduce(state: &state, action: .tick(time(1)))
        let hidden = SittingFeature.reduce(state: &state, action: .dismissReminder(time(1)))
        XCTAssertTrue(hidden.contains(.hideReminder))
        XCTAssertTrue(state.snapshot.reminderDue)
        XCTAssertFalse(SittingFeature.reduce(state: &state, action: .tick(time(2))).contains(.showReminder))
        _ = SittingFeature.reduce(state: &state, action: .presenceChanged(.unknown, time(2)))
        let recovered = SittingFeature.reduce(state: &state, action: .presenceChanged(.present, time(2)))
        XCTAssertFalse(recovered.contains(.showReminder))
        _ = SittingFeature.reduce(state: &state, action: .presenceChanged(.away, time(3)))
        let returned = SittingFeature.reduce(state: &state, action: .presenceChanged(.present, time(4)))
        XCTAssertFalse(returned.contains(.showReminder))
        for second in 5...13 {
            XCTAssertFalse(
                SittingFeature.reduce(state: &state, action: .tick(time(TimeInterval(second))))
                    .contains(.showReminder))
        }
        XCTAssertTrue(SittingFeature.reduce(state: &state, action: .tick(time(14))).contains(.showReminder))
    }

    func testLeavingForFiveMinutesAfterReminderRecordsAutomaticRest() {
        var settings = SittingSettings()
        settings.reminderInterval = 1
        var state = makeActiveState(settings: settings)
        let dayKey = DailyStats.dayKey(for: time(1).date, calendar: state.calendar)
        _ = SittingFeature.reduce(state: &state, action: .tick(time(1)))
        _ = SittingFeature.reduce(state: &state, action: .presenceChanged(.away, time(2)))

        for second in 3...301 {
            _ = SittingFeature.reduce(state: &state, action: .tick(time(TimeInterval(second))))
        }
        XCTAssertTrue(state.snapshot.reminderDue)
        XCTAssertEqual(state.snapshot.dailyStats[dayKey]?.automaticRestCount, 0)

        let completed = SittingFeature.reduce(state: &state, action: .tick(time(302)))
        XCTAssertEqual(completed.first, .persist)
        XCTAssertTrue(completed.contains(.cancelNotification))
        XCTAssertFalse(state.snapshot.reminderDue)
        XCTAssertEqual(state.snapshot.cycleSeconds, 0)
        XCTAssertEqual(state.snapshot.dailyStats[dayKey]?.automaticRestCount, 1)
        XCTAssertEqual(state.snapshot.dailyStats[dayKey]?.restPeriods.last?.seconds, 300)
        XCTAssertEqual(state.snapshot.dailyStats[dayKey]?.manualRestCount, 0)
        XCTAssertEqual(state.displayState(at: time(302).date).todayRestCount, 1)

        _ = SittingFeature.reduce(state: &state, action: .tick(time(600)))
        XCTAssertEqual(state.snapshot.dailyStats[dayKey]?.automaticRestCount, 1)
    }

    func testStalledAwayObservationDoesNotBecomeAutomaticRest() {
        var settings = SittingSettings()
        settings.reminderInterval = 1
        var state = makeActiveState(settings: settings)
        let dayKey = DailyStats.dayKey(for: time(1).date, calendar: state.calendar)
        _ = SittingFeature.reduce(state: &state, action: .tick(time(1)))
        _ = SittingFeature.reduce(state: &state, action: .presenceChanged(.away, time(2)))
        _ = SittingFeature.reduce(state: &state, action: .tick(time(302)))
        XCTAssertEqual(state.snapshot.dailyStats[dayKey]?.automaticRestCount, 0)
        XCTAssertTrue(state.snapshot.dailyStats[dayKey]?.restPeriods.isEmpty ?? true)
    }

    func testUnknownOrBriefAwayDoesNotRecordAutomaticRest() {
        var settings = SittingSettings()
        settings.reminderInterval = 1
        var state = makeActiveState(settings: settings)
        let dayKey = DailyStats.dayKey(for: time(1).date, calendar: state.calendar)
        _ = SittingFeature.reduce(state: &state, action: .tick(time(1)))
        _ = SittingFeature.reduce(state: &state, action: .presenceChanged(.away, time(2)))
        _ = SittingFeature.reduce(state: &state, action: .presenceChanged(.unknown, time(100)))
        _ = SittingFeature.reduce(state: &state, action: .tick(time(400)))
        XCTAssertTrue(state.snapshot.reminderDue)
        XCTAssertEqual(state.snapshot.dailyStats[dayKey]?.automaticRestCount, 0)

        _ = SittingFeature.reduce(state: &state, action: .presenceChanged(.away, time(401)))
        _ = SittingFeature.reduce(state: &state, action: .presenceChanged(.present, time(500)))
        XCTAssertTrue(state.snapshot.reminderDue)
        XCTAssertEqual(state.snapshot.dailyStats[dayKey]?.automaticRestCount, 0)
    }

    func testDueWithoutShownReminderDoesNotCountAutomaticRest() {
        var state = makeActiveState()
        state.snapshot.reminderDue = true
        state.snapshot.reminderAnnounced = false
        _ = SittingFeature.reduce(state: &state, action: .presenceChanged(.away, time(1)))
        _ = SittingFeature.reduce(state: &state, action: .tick(time(301)))

        XCTAssertTrue(state.snapshot.reminderDue)
        XCTAssertEqual(state.displayState(at: time(301).date).todayRestCount, 0)
    }

    func testBriefDetectionLossDoesNotRepeatReminderOrNotification() {
        var settings = SittingSettings()
        settings.reminderInterval = 1
        var state = makeActiveState(settings: settings)
        let due = SittingFeature.reduce(state: &state, action: .tick(time(1)))
        XCTAssertTrue(due.contains(.showReminder))
        XCTAssertTrue(due.contains(.sendNotification))
        XCTAssertTrue(due.contains(.playSound))

        let unknown = SittingFeature.reduce(state: &state, action: .presenceChanged(.unknown, time(2)))
        XCTAssertFalse(unknown.contains(.hideReminder))
        XCTAssertTrue(state.reminderVisible)
        XCTAssertFalse(state.isCounting)
        let recovered = SittingFeature.reduce(state: &state, action: .presenceChanged(.present, time(3)))
        XCTAssertFalse(recovered.contains(.showReminder))
        XCTAssertFalse(recovered.contains(.sendNotification))
        XCTAssertFalse(recovered.contains(.playSound))
        XCTAssertTrue(state.snapshot.reminderDue)

        let away = SittingFeature.reduce(state: &state, action: .presenceChanged(.away, time(4)))
        XCTAssertTrue(away.contains(.hideReminder))
        let returned = SittingFeature.reduce(state: &state, action: .presenceChanged(.present, time(5)))
        XCTAssertFalse(returned.contains(.showReminder))
        for second in 6...14 {
            _ = SittingFeature.reduce(state: &state, action: .tick(time(TimeInterval(second))))
        }
        let confirmed = SittingFeature.reduce(state: &state, action: .tick(time(15)))
        XCTAssertTrue(confirmed.contains(.showReminder))
        XCTAssertFalse(confirmed.contains(.sendNotification))
        XCTAssertFalse(confirmed.contains(.playSound))
    }

    func testVisibleReminderHidesAfterThreeSecondsOfUnknownPresence() {
        var settings = SittingSettings()
        settings.reminderInterval = 1
        var state = makeActiveState(settings: settings)
        _ = SittingFeature.reduce(state: &state, action: .tick(time(1)))
        _ = SittingFeature.reduce(state: &state, action: .presenceChanged(.unknown, time(2)))

        XCTAssertFalse(SittingFeature.reduce(state: &state, action: .tick(time(4.9))).contains(.hideReminder))
        let hidden = SittingFeature.reduce(state: &state, action: .tick(time(5)))
        XCTAssertTrue(hidden.contains(.hideReminder))
        XCTAssertFalse(state.reminderVisible)
        XCTAssertTrue(state.snapshot.reminderDue)

        _ = SittingFeature.reduce(state: &state, action: .presenceChanged(.present, time(6)))
        for second in 7...15 {
            XCTAssertFalse(
                SittingFeature.reduce(state: &state, action: .tick(time(TimeInterval(second))))
                    .contains(.showReminder))
        }
        let shown = SittingFeature.reduce(state: &state, action: .tick(time(16)))
        XCTAssertTrue(shown.contains(.showReminder))
        XCTAssertFalse(shown.contains(.playSound))
    }

    func testReminderBlurFollowsVisiblePanelAndSetting() {
        var settings = SittingSettings()
        settings.reminderInterval = 1
        settings.blurOnReminder = true
        var state = makeActiveState(settings: settings)
        XCTAssertFalse(state.isReminderBlurActive)

        _ = SittingFeature.reduce(state: &state, action: .tick(time(1)))
        XCTAssertTrue(state.isReminderBlurActive)
        _ = SittingFeature.reduce(state: &state, action: .presenceChanged(.unknown, time(2)))
        XCTAssertTrue(state.isReminderBlurActive)
        _ = SittingFeature.reduce(state: &state, action: .presenceChanged(.away, time(3)))
        XCTAssertFalse(state.isReminderBlurActive)
        _ = SittingFeature.reduce(state: &state, action: .presenceChanged(.present, time(4)))
        for second in 5...13 {
            _ = SittingFeature.reduce(state: &state, action: .tick(time(TimeInterval(second))))
        }
        _ = SittingFeature.reduce(state: &state, action: .tick(time(14)))
        XCTAssertTrue(state.isReminderBlurActive)

        _ = SittingFeature.reduce(state: &state, action: .snooze(5, time(14)))
        XCTAssertFalse(state.isReminderBlurActive)
        for second in 15...19 {
            _ = SittingFeature.reduce(state: &state, action: .tick(time(TimeInterval(second))))
        }
        XCTAssertTrue(state.isReminderBlurActive)

        settings.blurOnReminder = false
        _ = SittingFeature.reduce(state: &state, action: .settingsChanged(settings, time(19)))
        XCTAssertFalse(state.isReminderBlurActive)
        settings.blurOnReminder = true
        _ = SittingFeature.reduce(state: &state, action: .settingsChanged(settings, time(19)))
        XCTAssertTrue(state.isReminderBlurActive)

        _ = SittingFeature.reduce(state: &state, action: .dismissReminder(time(19)))
        XCTAssertFalse(state.isReminderBlurActive)
        _ = SittingFeature.reduce(state: &state, action: .presenceChanged(.away, time(20)))
        _ = SittingFeature.reduce(state: &state, action: .presenceChanged(.present, time(21)))
        for second in 22...31 {
            _ = SittingFeature.reduce(state: &state, action: .tick(time(TimeInterval(second))))
        }
        XCTAssertTrue(state.isReminderBlurActive)
        _ = SittingFeature.reduce(state: &state, action: .startRest(time(31)))
        XCTAssertFalse(state.isReminderBlurActive)
    }

    func testReminderBlurClearsOnLockAndCameraLoss() {
        var settings = SittingSettings()
        settings.reminderInterval = 1
        settings.blurOnReminder = true
        var state = makeActiveState(settings: settings)
        _ = SittingFeature.reduce(state: &state, action: .tick(time(1)))
        XCTAssertTrue(state.isReminderBlurActive)

        let locked = SittingContext(cameraTrackingActive: true, screenActive: false, cameraAuthorized: true)
        _ = SittingFeature.reduce(state: &state, action: .contextChanged(locked, time(2)))
        XCTAssertFalse(state.isReminderBlurActive)

        let active = SittingContext(cameraTrackingActive: true, screenActive: true, cameraAuthorized: true)
        _ = SittingFeature.reduce(state: &state, action: .contextChanged(active, time(3)))
        _ = SittingFeature.reduce(state: &state, action: .presenceChanged(.present, time(4)))
        for second in 5...14 {
            _ = SittingFeature.reduce(state: &state, action: .tick(time(TimeInterval(second))))
        }
        XCTAssertTrue(state.isReminderBlurActive)

        let cameraLost = SittingContext(cameraTrackingActive: true, screenActive: true, cameraAuthorized: false)
        _ = SittingFeature.reduce(state: &state, action: .contextChanged(cameraLost, time(15)))
        XCTAssertFalse(state.isReminderBlurActive)
    }

    func testRestoredPendingReminderShowsPanelWithoutRepeatingAnnouncement() {
        var settings = SittingSettings()
        settings.reminderInterval = 1
        var state = makeActiveState(settings: settings)
        let due = SittingFeature.reduce(state: &state, action: .tick(time(1)))
        XCTAssertTrue(due.contains(.sendNotification))
        XCTAssertEqual(state.snapshot.reminderAnnounced, true)

        var restored = SittingFeature.State(snapshot: state.snapshot)
        let context = SittingContext(cameraTrackingActive: true, screenActive: true, cameraAuthorized: true)
        _ = SittingFeature.reduce(state: &restored, action: .contextChanged(context, time(100)))
        let returned = SittingFeature.reduce(state: &restored, action: .presenceChanged(.present, time(101)))
        XCTAssertFalse(returned.contains(.showReminder))
        for second in 102...110 {
            _ = SittingFeature.reduce(state: &restored, action: .tick(time(TimeInterval(second))))
        }
        let confirmed = SittingFeature.reduce(state: &restored, action: .tick(time(111)))
        XCTAssertTrue(confirmed.contains(.showReminder))
        XCTAssertFalse(returned.contains(.sendNotification))
        XCTAssertFalse(confirmed.contains(.sendNotification))
        XCTAssertFalse(confirmed.contains(.playSound))
    }

    func testDueWhileAwayAnnouncesAfterRestartAndReturn() {
        var settings = SittingSettings()
        settings.reminderInterval = 1
        var snapshot = SittingSnapshot(settings: settings)
        snapshot.cycleSeconds = 1
        var state = SittingFeature.State(snapshot: snapshot)
        let context = SittingContext(cameraTrackingActive: true, screenActive: true, cameraAuthorized: true)
        _ = SittingFeature.reduce(state: &state, action: .contextChanged(context, time(0)))
        let due = SittingFeature.reduce(state: &state, action: .tick(time(1)))
        XCTAssertTrue(state.snapshot.reminderDue)
        XCTAssertNil(state.snapshot.reminderAnnounced)
        XCTAssertFalse(due.contains(.showReminder))

        var restored = SittingFeature.State(snapshot: state.snapshot)
        _ = SittingFeature.reduce(state: &restored, action: .contextChanged(context, time(100)))
        let returned = SittingFeature.reduce(state: &restored, action: .presenceChanged(.present, time(101)))
        XCTAssertFalse(returned.contains(.showReminder))
        for second in 102...110 {
            _ = SittingFeature.reduce(state: &restored, action: .tick(time(TimeInterval(second))))
        }
        let confirmed = SittingFeature.reduce(state: &restored, action: .tick(time(111)))
        XCTAssertEqual(confirmed.first, .persist)
        XCTAssertTrue(confirmed.contains(.showReminder))
        XCTAssertTrue(confirmed.contains(.sendNotification))
        XCTAssertTrue(confirmed.contains(.playSound))
        XCTAssertEqual(restored.snapshot.reminderAnnounced, true)
    }

    func testThresholdReachedAsPresenceBecomesUnknownStaysSilentUntilReturn() {
        var settings = SittingSettings()
        settings.reminderInterval = 10
        var state = makeActiveState(settings: settings)
        for second in 1...9 {
            _ = SittingFeature.reduce(state: &state, action: .tick(time(TimeInterval(second))))
        }

        let lost = SittingFeature.reduce(state: &state, action: .presenceChanged(.unknown, time(10)))
        XCTAssertTrue(state.snapshot.reminderDue)
        XCTAssertFalse(lost.contains(.showReminder))
        XCTAssertFalse(lost.contains(.playSound))
        XCTAssertFalse(lost.contains(.sendNotification))

        let away = SittingFeature.reduce(state: &state, action: .presenceChanged(.away, time(13)))
        let awayTick = SittingFeature.reduce(state: &state, action: .tick(time(20)))
        XCTAssertFalse(away.contains(.playSound))
        XCTAssertFalse(awayTick.contains(.playSound))
        XCTAssertFalse(state.reminderVisible)

        let returned = SittingFeature.reduce(state: &state, action: .presenceChanged(.present, time(21)))
        XCTAssertFalse(returned.contains(.showReminder))
        _ = SittingFeature.reduce(state: &state, action: .tick(time(22)))
        let leftAgain = SittingFeature.reduce(state: &state, action: .presenceChanged(.unknown, time(23)))
        XCTAssertFalse(leftAgain.contains(.showReminder))
        _ = SittingFeature.reduce(state: &state, action: .presenceChanged(.present, time(30)))
        for second in 31...39 {
            XCTAssertFalse(
                SittingFeature.reduce(state: &state, action: .tick(time(TimeInterval(second))))
                    .contains(.showReminder))
        }
        let confirmed = SittingFeature.reduce(state: &state, action: .tick(time(40)))
        XCTAssertTrue(confirmed.contains(.showReminder))
        XCTAssertTrue(confirmed.contains(.playSound))
    }

    func testRestoredSnapshotResetsLongExitGapAndDoesNotCountUnobservedTime() {
        var state = makeActiveState()
        for second in 1...5 {
            _ = SittingFeature.reduce(state: &state, action: .tick(time(TimeInterval(second))))
        }
        var restored = SittingFeature.State(snapshot: state.snapshot)
        let context = SittingContext(cameraTrackingActive: true, screenActive: true, cameraAuthorized: true)
        _ = SittingFeature.reduce(state: &restored, action: .contextChanged(context, time(3600)))
        _ = SittingFeature.reduce(state: &restored, action: .presenceChanged(.present, time(3600)))
        XCTAssertEqual(restored.snapshot.cycleSeconds, 0)
        _ = SittingFeature.reduce(state: &restored, action: .tick(time(7200)))
        XCTAssertEqual(restored.snapshot.cycleSeconds, 0)
        _ = SittingFeature.reduce(state: &restored, action: .tick(time(7201)))
        XCTAssertEqual(restored.snapshot.cycleSeconds, 1)
        _ = SittingFeature.reduce(state: &restored, action: .tick(time(7199)))
        XCTAssertEqual(restored.snapshot.cycleSeconds, 1)
    }

    func testLongGapWhilePresentDoesNotAccrue() {
        var state = makeActiveState()
        _ = SittingFeature.reduce(state: &state, action: .tick(time(1)))
        _ = SittingFeature.reduce(state: &state, action: .tick(time(3.6)))
        XCTAssertEqual(state.snapshot.cycleSeconds, 1)
        _ = SittingFeature.reduce(state: &state, action: .tick(time(4.6)))
        XCTAssertEqual(state.snapshot.cycleSeconds, 2, accuracy: 0.000_001)
        XCTAssertEqual(state.displayState(at: time(4.6).date).todaySeconds, 2, accuracy: 0.000_001)
        XCTAssertEqual(state.displayState(at: time(4.6).date).todayLongestContinuousSeconds, 1)
    }

    func testMidnightSplitsDailyStatsUsingMonotonicDuration() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let midnight = calendar.date(from: DateComponents(year: 2026, month: 11, day: 7))!
        let start = midnight.addingTimeInterval(-2)
        var state = SittingFeature.State(snapshot: SittingSnapshot(), calendar: calendar)
        let context = SittingContext(cameraTrackingActive: true, screenActive: true, cameraAuthorized: true)
        _ = SittingFeature.reduce(state: &state, action: .contextChanged(context, time(0, base: start)))
        _ = SittingFeature.reduce(state: &state, action: .presenceChanged(.present, time(0, base: start)))
        for second in 1...4 {
            _ = SittingFeature.reduce(state: &state, action: .tick(time(TimeInterval(second), base: start)))
        }
        XCTAssertEqual(state.snapshot.dailyStats["2026-11-06"]?.presentSeconds, 2)
        XCTAssertEqual(state.snapshot.dailyStats["2026-11-07"]?.presentSeconds, 2)
        XCTAssertEqual(state.snapshot.dailyStats["2026-11-06"]?.longestContinuousSeconds, 2)
        XCTAssertEqual(state.snapshot.dailyStats["2026-11-07"]?.longestContinuousSeconds, 2)
    }

    func testWallClockJumpDoesNotChangeEffectiveDuration() {
        var state = makeActiveState()
        let base = baseDate
        _ = SittingFeature.reduce(
            state: &state, action: .tick(SittingTime(uptime: 1, date: base.addingTimeInterval(1))))
        _ = SittingFeature.reduce(
            state: &state, action: .tick(SittingTime(uptime: 2, date: base.addingTimeInterval(-3600))))
        _ = SittingFeature.reduce(
            state: &state, action: .tick(SittingTime(uptime: 3, date: base.addingTimeInterval(7200))))

        XCTAssertEqual(state.snapshot.cycleSeconds, 3)
        XCTAssertEqual(state.snapshot.dailyStats.values.reduce(0) { $0 + $1.presentSeconds }, 3)
    }

    func testTimeZoneChangeDoesNotChangeEffectiveDuration() {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        var state = SittingFeature.State(snapshot: SittingSnapshot(), calendar: utc)
        let context = SittingContext(cameraTrackingActive: true, screenActive: true, cameraAuthorized: true)
        _ = SittingFeature.reduce(state: &state, action: .contextChanged(context, time(0)))
        _ = SittingFeature.reduce(state: &state, action: .presenceChanged(.present, time(0)))
        _ = SittingFeature.reduce(state: &state, action: .tick(time(1)))

        var shifted = Calendar(identifier: .gregorian)
        shifted.timeZone = TimeZone(secondsFromGMT: 9 * 3600)!
        state.calendar = shifted
        _ = SittingFeature.reduce(state: &state, action: .tick(time(2)))

        XCTAssertEqual(state.snapshot.cycleSeconds, 2)
        XCTAssertEqual(state.snapshot.dailyStats.values.reduce(0) { $0 + $1.presentSeconds }, 2)
    }
}
