import Foundation

/// Independent sitting reminder state machine. Camera frames never enter this type.
enum SittingFeature {
    struct State {
        var snapshot: SittingSnapshot
        var presence: SittingPresence = .unknown
        var context = SittingContext()
        var calendar: Calendar

        // Runtime-only bookkeeping. None of these values survives an app restart.
        var lastTime: SittingTime?
        var awaySinceUptime: TimeInterval?
        var awayObservedSeconds: TimeInterval = 0
        var unknownSinceUptime: TimeInterval?
        var didResetForCurrentAway = false
        var reminderVisible = false
        var previousDaySummaryForCurrentReminder: SittingPreviousDaySummary?
        var reminderDismissed = false
        var continuousPresenceSeconds: TimeInterval = 0
        var continuousDayKey: String?
        var continuousDaySeconds: TimeInterval = 0
        var reminderFollowUpRemainingSeconds: TimeInterval?
        var restPresentSinceUptime: TimeInterval?
        var restWasAway = false
        var restReturnCanAutoEnd = false
        var restPromptVisible = false
        var restStartedUptime: TimeInterval?
        var lastPersistedUptime: TimeInterval?

        init(snapshot: SittingSnapshot = SittingSnapshot(), calendar: Calendar = .current) {
            self.snapshot = snapshot
            self.calendar = calendar
        }

        mutating func resetContinuousPresence() {
            continuousPresenceSeconds = 0
            continuousDayKey = nil
            continuousDaySeconds = 0
        }

        var isCounting: Bool {
            snapshot.settings.isEnabled && !snapshot.isResting && context.canCount && presence == .present
        }

        var isReminderBlurActive: Bool {
            reminderVisible && snapshot.settings.isEnabled && snapshot.settings.blurOnReminder
                && context.canCount
        }

        func displayState(at date: Date) -> SittingDisplayState {
            let today = snapshot.dailyStats[DailyStats.dayKey(for: date, calendar: calendar)]
            let remaining =
                snapshot.reminderDue
                ? 0
                : (snapshot.snoozeRemainingSeconds
                    ?? max(0, snapshot.settings.reminderInterval - snapshot.cycleSeconds))
            return SittingDisplayState(
                isEnabled: snapshot.settings.isEnabled,
                isResting: snapshot.isResting,
                restTargetRemainingSeconds: snapshot.isResting
                    ? snapshot.restStartedAt.map {
                        max(0, SittingFeature.suggestedRestDuration - date.timeIntervalSince($0))
                    }
                    : nil,
                presence: presence,
                canCount: snapshot.settings.isEnabled && context.canCount,
                cycleSeconds: snapshot.cycleSeconds,
                continuousPresenceSeconds: continuousPresenceSeconds,
                secondsUntilReminder: remaining,
                todaySeconds: today?.presentSeconds ?? 0,
                todayLongestContinuousSeconds: today?.longestContinuousSeconds,
                todayRestCount: (today?.manualRestCount ?? 0) + (today?.automaticRestCount ?? 0),
                reminderDue: snapshot.reminderDue
            )
        }
    }

    enum Action {
        case contextChanged(SittingContext, SittingTime)
        case presenceChanged(SittingPresence, SittingTime)
        case tick(SittingTime)
        case startRest(SittingTime)
        case endRest(SittingTime)
        case snooze(TimeInterval, SittingTime)
        case dismissReminder(SittingTime)
        case dismissRestPrompt(SittingTime)
        case settingsChanged(SittingSettings, SittingTime)
        case postureEvent(SittingTime)
        case blurEvent(SittingTime)

        var time: SittingTime {
            switch self {
            case .contextChanged(_, let time), .presenceChanged(_, let time), .snooze(_, let time),
                .settingsChanged(_, let time):
                return time
            case .tick(let time), .startRest(let time), .endRest(let time), .dismissReminder(let time),
                .dismissRestPrompt(let time), .postureEvent(let time), .blurEvent(let time):
                return time
            }
        }
    }

    enum RestPromptReason: Equatable {
        case returned
        case stillPresent
    }

    enum Effect: Equatable {
        case persist
        case refreshUI
        case showReminder
        case hideReminder
        case sendNotification
        case cancelNotification
        case playSound
        case showRestPrompt(RestPromptReason)
        case hideRestPrompt
    }

    /// A delayed tick is not evidence that the camera observed the user
    /// throughout the gap (for example, after sleep or a stalled capture).
    private static let maximumObservedGap: TimeInterval = 2.5
    private static let persistenceInterval: TimeInterval = 60
    private static let restPresenceReminderInterval: TimeInterval = 5 * 60
    private static let minimumRestAwayBeforeAutoEnd: TimeInterval = 60
    private static let minimumReturnPresence: TimeInterval = 60
    private static let minimumManualRestDuration: TimeInterval = 60
    static let suggestedRestDuration: TimeInterval = 5 * 60
    private static let automaticRestAwayDuration: TimeInterval = 5 * 60
    private static let reminderFollowUpInterval: TimeInterval = 5 * 60
    private static let minimumPresenceBeforeReminder: TimeInterval = 10
    private static let maximumReminderUnknownGrace: TimeInterval = 3

    static func reduce(state: inout State, action: Action) -> [Effect] {
        let time = action.time
        if let previous = state.lastTime, time.uptime < previous.uptime {
            return []
        }

        let originalSnapshot = state.snapshot
        var effects: [Effect] = []
        let todayKey = DailyStats.dayKey(for: time.date, calendar: state.calendar)
        let currentDaySeconds = state.snapshot.dailyStats[todayKey]?.presentSeconds ?? 0
        let legacyCycleIncludesEarlierDay =
            state.snapshot.lastCreditedAt == nil && !state.snapshot.dailyStats.isEmpty
            && state.snapshot.cycleSeconds > currentDaySeconds + 0.001
        let resumingObservation: Bool
        switch action {
        case .contextChanged(let context, _):
            resumingObservation = !state.context.canCount && context.canCount
        case .presenceChanged(.present, _):
            resumingObservation = state.presence != .present
        default:
            resumingObservation = false
        }
        let inactiveLongEnough =
            state.snapshot.lastCreditedAt.map {
                time.date.timeIntervalSince($0) >= max(60, state.snapshot.settings.longAwayResetInterval)
            } == true
        if !state.snapshot.isResting && (legacyCycleIncludesEarlierDay || resumingObservation && inactiveLongEnough) {
            resetCycle(state: &state)
        }
        accountTime(state: &state, until: time)

        switch action {
        case .contextChanged(let context, _):
            if state.context != context {
                state.context = context
                state.presence = .unknown
                state.unknownSinceUptime = time.uptime
                state.awaySinceUptime = nil
                state.awayObservedSeconds = 0
                state.didResetForCurrentAway = false
                state.reminderDismissed = false
                state.resetContinuousPresence()
                state.restPresentSinceUptime = nil
                state.restWasAway = false
                state.restReturnCanAutoEnd = false
            }

        case .presenceChanged(let presence, _):
            if state.presence != presence {
                let wasAway = state.presence == .away
                let canAutoEndAfterReturn =
                    state.snapshot.isResting && wasAway && presence == .present
                    && state.context.canCount
                    && state.awaySinceUptime.map {
                        time.uptime - $0 >= minimumRestAwayBeforeAutoEnd
                    } == true
                if wasAway && presence == .present {
                    state.reminderDismissed = false
                }
                state.presence = presence
                state.unknownSinceUptime = presence == .unknown ? time.uptime : nil
                if presence != .present { state.resetContinuousPresence() }
                if state.snapshot.isResting {
                    switch presence {
                    case .present:
                        state.restPresentSinceUptime = time.uptime
                        if wasAway { state.restWasAway = true }
                        state.restReturnCanAutoEnd = canAutoEndAfterReturn
                    case .away:
                        state.restPresentSinceUptime = nil
                        state.restWasAway = true
                        state.restReturnCanAutoEnd = false
                    case .unknown:
                        state.restPresentSinceUptime = nil
                        state.restReturnCanAutoEnd = false
                    }
                }
                if presence == .away && state.context.canCount {
                    state.awaySinceUptime = time.uptime
                    state.awayObservedSeconds = 0
                    state.didResetForCurrentAway = false
                } else {
                    state.awaySinceUptime = nil
                    state.awayObservedSeconds = 0
                    state.didResetForCurrentAway = false
                }
            }

        case .tick:
            break

        case .startRest:
            if state.snapshot.settings.isEnabled && !state.snapshot.isResting {
                state.snapshot.isResting = true
                state.snapshot.restStartedAt = time.date
                state.restStartedUptime = time.uptime
                if state.snapshot.reminderDue { effects.append(.cancelNotification) }
                state.reminderDismissed = false
                state.reminderFollowUpRemainingSeconds = nil
                state.resetContinuousPresence()
                state.restPresentSinceUptime = state.presence == .present ? time.uptime : nil
                state.restWasAway = state.presence == .away
                state.restReturnCanAutoEnd = false
                if state.presence == .away && state.context.canCount {
                    state.awaySinceUptime = time.uptime
                }
            }

        case .endRest:
            if state.snapshot.isResting {
                let elapsed =
                    state.restStartedUptime.map { time.uptime - $0 }
                    ?? state.snapshot.restStartedAt.map { time.date.timeIntervalSince($0) }
                if elapsed.map({ $0 >= minimumManualRestDuration }) != false {
                    finishRest(state: &state, at: time)
                } else {
                    state.snapshot.isResting = false
                    state.snapshot.restStartedAt = nil
                    state.restStartedUptime = nil
                    state.snapshot.reminderAnnounced = false
                    state.reminderDismissed = false
                    state.restPresentSinceUptime = nil
                    state.restWasAway = false
                    state.restReturnCanAutoEnd = false
                }
            }

        case .snooze(let duration, _):
            if state.snapshot.reminderDue, duration > 0 {
                state.snapshot.reminderDue = false
                state.snapshot.snoozeRemainingSeconds = duration
                state.reminderDismissed = false
                state.reminderFollowUpRemainingSeconds = nil
            }

        case .dismissReminder:
            state.reminderDismissed = true
            if state.snapshot.reminderDue {
                state.reminderFollowUpRemainingSeconds = reminderFollowUpInterval
            }

        case .dismissRestPrompt:
            state.restPromptVisible = false
            state.restPresentSinceUptime = state.presence == .present ? time.uptime : nil
            state.restWasAway = false
            state.restReturnCanAutoEnd = false
            effects.append(.hideRestPrompt)

        case .settingsChanged(let settings, _):
            let wasEnabled = state.snapshot.settings.isEnabled
            let intervalChanged = state.snapshot.settings.reminderInterval != settings.reminderInterval
            state.snapshot.settings = settings
            if intervalChanged {
                // An old snooze belongs to the previous interval. Re-evaluate
                // the current cycle against the new interval below.
                state.snapshot.snoozeRemainingSeconds = nil
                state.snapshot.reminderDue = false
                state.reminderDismissed = false
                state.reminderFollowUpRemainingSeconds = nil
            }
            if !wasEnabled && settings.isEnabled {
                // Do not reuse a camera observation made before re-enabling.
                state.presence = .unknown
                state.unknownSinceUptime = time.uptime
                state.resetContinuousPresence()
            }
            if !settings.isEnabled {
                state.awaySinceUptime = nil
                state.restPresentSinceUptime = nil
                state.restWasAway = false
                state.restReturnCanAutoEnd = false
                state.resetContinuousPresence()
                state.reminderFollowUpRemainingSeconds = nil
            }

        case .postureEvent:
            recordEvent(state: &state, at: time, posture: true)

        case .blurEvent:
            recordEvent(state: &state, at: time, posture: false)
        }

        if state.snapshot.isResting, state.restReturnCanAutoEnd,
            state.presence == .present, state.context.canCount,
            state.restPresentSinceUptime.map({ time.uptime - $0 >= minimumReturnPresence }) == true
        {
            finishRest(state: &state, at: time)
        }

        // A full, camera-confirmed break after a due reminder counts even if
        // the user walked away without pressing Start Break.
        if !state.snapshot.isResting, state.snapshot.reminderDue,
            state.snapshot.reminderAnnounced == true,
            state.snapshot.settings.isEnabled, state.context.canCount,
            state.presence == .away,
            state.awayObservedSeconds >= automaticRestAwayDuration
        {
            var stats = state.snapshot.dailyStats[todayKey] ?? SittingDailyStats(dayKey: todayKey)
            stats.automaticRestCount += 1
            state.snapshot.dailyStats[todayKey] = stats
            appendObservedPeriod(
                state: &state,
                from: time.date.addingTimeInterval(-automaticRestAwayDuration), to: time.date,
                resting: true)
            resetCycle(state: &state)
            state.didResetForCurrentAway = true
        }

        if state.presence == .away, state.context.canCount, state.snapshot.settings.isEnabled,
            !state.snapshot.isResting,
            !state.didResetForCurrentAway, let awaySince = state.awaySinceUptime,
            time.uptime - awaySince >= max(1, state.snapshot.settings.longAwayResetInterval)
        {
            resetCycle(state: &state)
            state.didResetForCurrentAway = true
        }

        if state.snapshot.settings.isEnabled, !state.snapshot.isResting, !state.snapshot.reminderDue,
            state.snapshot.snoozeRemainingSeconds == nil,
            state.snapshot.cycleSeconds >= max(1, state.snapshot.settings.reminderInterval)
        {
            state.snapshot.reminderDue = true
        }

        if !state.snapshot.reminderDue, state.snapshot.reminderAnnounced == true {
            state.snapshot.reminderAnnounced = false
        }

        if originalSnapshot.reminderDue && !state.snapshot.reminderDue
            || originalSnapshot.settings.isEnabled && !state.snapshot.settings.isEnabled
            || originalSnapshot.settings.notificationsEnabled && !state.snapshot.settings.notificationsEnabled
        {
            effects.append(.cancelNotification)
        }

        // Keep an already visible panel through brief detection loss, but do
        // not leave it on screen indefinitely when observation has stopped.
        let canShowReminder =
            state.isCounting
            || state.reminderVisible && state.presence == .unknown
                && state.snapshot.settings.isEnabled && state.context.canCount
                && state.unknownSinceUptime.map { time.uptime - $0 < maximumReminderUnknownGrace } == true
        let shouldPresent =
            !state.snapshot.isResting && state.snapshot.reminderDue && canShowReminder
            && !state.reminderDismissed
            && (state.reminderVisible
                || !originalSnapshot.reminderDue && originalSnapshot.snoozeRemainingSeconds == nil
                || state.continuousPresenceSeconds >= minimumPresenceBeforeReminder)
        if shouldPresent && !state.reminderVisible {
            state.reminderVisible = true
            state.reminderFollowUpRemainingSeconds = nil
            var todayStats = state.snapshot.dailyStats[todayKey] ?? SittingDailyStats(dayKey: todayKey)
            if let count = todayStats.reminderCount, count < Int.max - 1 {
                todayStats.reminderCount = count + 1
            }
            state.snapshot.dailyStats[todayKey] = todayStats
            let hour = state.calendar.component(.hour, from: time.date)
            if (5..<12).contains(hour), state.snapshot.lastDailySummaryDayKey != todayKey {
                let yesterday =
                    state.calendar.date(byAdding: .day, value: -1, to: time.date)
                    ?? time.date.addingTimeInterval(-86_400)
                let yesterdayKey = DailyStats.dayKey(for: yesterday, calendar: state.calendar)
                let yesterdayStats = state.snapshot.dailyStats[yesterdayKey]
                state.previousDaySummaryForCurrentReminder = SittingPreviousDaySummary(
                    presentSeconds: yesterdayStats?.presentSeconds,
                    longestContinuousSeconds: yesterdayStats?.longestContinuousSeconds,
                    reminderCount: yesterdayStats?.reminderCount)
                state.snapshot.lastDailySummaryDayKey = todayKey
            } else {
                state.previousDaySummaryForCurrentReminder = nil
            }
            effects.append(.showReminder)
            if state.snapshot.reminderAnnounced != true {
                state.snapshot.reminderAnnounced = true
                if state.snapshot.settings.notificationsEnabled { effects.append(.sendNotification) }
                if state.snapshot.settings.soundEnabled { effects.append(.playSound) }
            }
        } else if !shouldPresent && state.reminderVisible {
            state.reminderVisible = false
            effects.append(.hideReminder)
        }

        let shouldShowRestPrompt =
            state.snapshot.isResting && state.snapshot.settings.isEnabled
            && state.context.canCount
            && state.presence == .present
            && (state.restPromptVisible
                || state.restWasAway
                    && state.restPresentSinceUptime.map({ time.uptime - $0 >= minimumReturnPresence }) == true
                || state.restPresentSinceUptime.map {
                    time.uptime - $0 >= restPresenceReminderInterval
                } == true)
        if shouldShowRestPrompt && !state.restPromptVisible {
            let reason: RestPromptReason = state.restWasAway ? .returned : .stillPresent
            state.restPromptVisible = true
            state.restWasAway = false
            effects.append(.showRestPrompt(reason))
            if state.snapshot.settings.soundEnabled { effects.append(.playSound) }
        } else if !shouldShowRestPrompt && state.restPromptVisible {
            state.restPromptVisible = false
            effects.append(.hideRestPrompt)
        }

        if state.snapshot != originalSnapshot {
            let reminderTransition = state.snapshot.reminderDue != originalSnapshot.reminderDue
            let announcementChanged = state.snapshot.reminderAnnounced != originalSnapshot.reminderAnnounced
            let dailySummaryChanged =
                state.snapshot.lastDailySummaryDayKey != originalSnapshot.lastDailySummaryDayKey
            let cycleReset = originalSnapshot.cycleSeconds > 0 && state.snapshot.cycleSeconds == 0
            if reminderTransition || announcementChanged || dailySummaryChanged || cycleReset
                || state.lastPersistedUptime == nil
                || time.uptime - (state.lastPersistedUptime ?? 0) >= persistenceInterval
                || !isTick(action)
            {
                state.lastPersistedUptime = time.uptime
                // Save the due/reset state before presenting a reminder.
                effects.insert(.persist, at: 0)
            }
        }
        effects.append(.refreshUI)
        return effects
    }

    private static func isTick(_ action: Action) -> Bool {
        if case .tick = action { return true }
        return false
    }

    private static func finishRest(state: inout State, at time: SittingTime) {
        if let startedAt = state.snapshot.restStartedAt, time.date >= startedAt {
            appendObservedPeriod(state: &state, from: startedAt, to: time.date, resting: true)
        }
        let key = DailyStats.dayKey(for: time.date, calendar: state.calendar)
        var stats = state.snapshot.dailyStats[key] ?? SittingDailyStats(dayKey: key)
        stats.manualRestCount += 1
        state.snapshot.dailyStats[key] = stats
        state.snapshot.isResting = false
        state.snapshot.restStartedAt = nil
        state.restStartedUptime = nil
        resetCycle(state: &state)
        state.reminderDismissed = false
        state.reminderFollowUpRemainingSeconds = nil
        state.resetContinuousPresence()
        state.restPresentSinceUptime = nil
        state.restWasAway = false
        state.restReturnCanAutoEnd = false
    }

    private static func resetCycle(state: inout State) {
        state.snapshot.cycleSeconds = 0
        state.snapshot.snoozeRemainingSeconds = nil
        state.snapshot.reminderDue = false
        state.reminderDismissed = false
        state.reminderFollowUpRemainingSeconds = nil
    }

    private static func accountTime(state: inout State, until time: SittingTime) {
        defer { state.lastTime = time }
        guard let previous = state.lastTime else { return }
        let delta = time.uptime - previous.uptime
        guard delta > 0 else { return }
        guard delta <= maximumObservedGap else {
            state.awayObservedSeconds = 0
            state.resetContinuousPresence()
            return
        }

        if state.context.canCount && state.presence == .away {
            state.awayObservedSeconds += delta
            appendObservedPeriod(
                state: &state,
                from: time.date.addingTimeInterval(-delta), to: time.date, resting: false)
        }
        guard state.isCounting else { return }

        state.snapshot.cycleSeconds += delta
        state.snapshot.lastCreditedAt = time.date
        state.continuousPresenceSeconds += delta
        if let remaining = state.reminderFollowUpRemainingSeconds {
            let nextRemaining = remaining - delta
            if nextRemaining <= 0 {
                state.reminderFollowUpRemainingSeconds = nil
                state.reminderDismissed = false
                state.snapshot.reminderAnnounced = false
            } else {
                state.reminderFollowUpRemainingSeconds = nextRemaining
            }
        }
        if let remaining = state.snapshot.snoozeRemainingSeconds {
            let nextRemaining = remaining - delta
            if nextRemaining <= 0 {
                state.snapshot.snoozeRemainingSeconds = nil
                state.snapshot.reminderDue = true
                state.reminderDismissed = false
            } else {
                state.snapshot.snoozeRemainingSeconds = nextRemaining
            }
        }

        // Use the wall clock only to label days. The amount credited comes
        // exclusively from monotonic uptime, so clock changes cannot add time.
        var cursor = time.date.addingTimeInterval(-delta)
        let end = time.date
        while cursor < end {
            let dayStart = state.calendar.startOfDay(for: cursor)
            guard let nextDay = state.calendar.date(byAdding: .day, value: 1, to: dayStart),
                nextDay > cursor
            else { break }
            let credited = min(end.timeIntervalSince(cursor), nextDay.timeIntervalSince(cursor))
            guard credited > 0 else { break }
            let key = DailyStats.dayKey(for: cursor, calendar: state.calendar)
            if state.continuousDayKey != key {
                state.continuousDayKey = key
                state.continuousDaySeconds = 0
            }
            state.continuousDaySeconds += credited
            var stats = state.snapshot.dailyStats[key] ?? SittingDailyStats(dayKey: key)
            stats.presentSeconds += credited
            appendPeriod(
                to: &stats.presentPeriods, from: cursor, to: cursor.addingTimeInterval(credited), seconds: credited)
            stats.longestContinuousSeconds = max(
                stats.longestContinuousSeconds ?? 0, state.continuousDaySeconds)
            state.snapshot.dailyStats[key] = stats
            cursor = cursor.addingTimeInterval(credited)
        }
    }

    private static func appendObservedPeriod(
        state: inout State, from start: Date, to end: Date, resting: Bool
    ) {
        var cursor = start
        while cursor < end {
            let dayStart = state.calendar.startOfDay(for: cursor)
            guard let nextDay = state.calendar.date(byAdding: .day, value: 1, to: dayStart), nextDay > cursor else {
                break
            }
            let credited = min(end.timeIntervalSince(cursor), nextDay.timeIntervalSince(cursor))
            guard credited > 0 else { break }
            let key = DailyStats.dayKey(for: cursor, calendar: state.calendar)
            var stats = state.snapshot.dailyStats[key] ?? SittingDailyStats(dayKey: key)
            if resting {
                appendPeriod(
                    to: &stats.restPeriods, from: cursor, to: cursor.addingTimeInterval(credited), seconds: credited)
            } else {
                appendPeriod(
                    to: &stats.awayPeriods, from: cursor, to: cursor.addingTimeInterval(credited), seconds: credited)
            }
            state.snapshot.dailyStats[key] = stats
            cursor = cursor.addingTimeInterval(credited)
        }
    }

    private static func appendPeriod(
        to periods: inout [SittingPeriod], from start: Date, to end: Date, seconds: TimeInterval
    ) {
        if let last = periods.indices.last,
            start.timeIntervalSince(periods[last].endedAt) >= -0.25,
            start.timeIntervalSince(periods[last].endedAt) < 0.25
        {
            periods[last].endedAt = max(periods[last].endedAt, end)
            periods[last].seconds += seconds
        } else {
            periods.append(SittingPeriod(startedAt: start, endedAt: end, seconds: seconds))
        }
    }

    private static func recordEvent(state: inout State, at time: SittingTime, posture: Bool) {
        guard state.snapshot.settings.isEnabled, !posture || state.isCounting else { return }
        let key = DailyStats.dayKey(for: time.date, calendar: state.calendar)
        var stats = state.snapshot.dailyStats[key] ?? SittingDailyStats(dayKey: key)
        if posture { stats.postureEventCount += 1 } else { stats.blurEventCount += 1 }
        if state.isCounting, let last = stats.presentPeriods.indices.last,
            abs(stats.presentPeriods[last].endedAt.timeIntervalSince(time.date)) < maximumObservedGap
        {
            if posture {
                stats.presentPeriods[last].postureEventCount += 1
            } else {
                stats.presentPeriods[last].blurEventCount += 1
            }
        }
        state.snapshot.dailyStats[key] = stats
    }
}
