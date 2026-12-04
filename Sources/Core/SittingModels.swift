import Foundation

enum SittingPresence: String, Codable, Equatable {
    case unknown
    case present
    case away
}

struct SittingSettings: Codable, Equatable {
    var isEnabled = true
    var reminderInterval: TimeInterval = 45 * 60
    var awayThreshold: TimeInterval = 3
    var longAwayResetInterval: TimeInterval = 10 * 60
    var soundEnabled = true
    var notificationsEnabled = true
    var blurOnReminder = false

    init() {}

    private enum CodingKeys: String, CodingKey {
        case isEnabled
        case reminderInterval
        case awayThreshold
        case longAwayResetInterval
        case soundEnabled
        case notificationsEnabled
        case blurOnReminder
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        isEnabled = try values.decode(Bool.self, forKey: .isEnabled)
        reminderInterval = try values.decode(TimeInterval.self, forKey: .reminderInterval)
        awayThreshold = try values.decode(TimeInterval.self, forKey: .awayThreshold)
        longAwayResetInterval = try values.decode(TimeInterval.self, forKey: .longAwayResetInterval)
        soundEnabled = try values.decode(Bool.self, forKey: .soundEnabled)
        notificationsEnabled = try values.decode(Bool.self, forKey: .notificationsEnabled)
        // Existing sitting.json files predate this setting. Keep their data
        // and leave the new visual effect off until the user enables it.
        blurOnReminder = try values.decodeIfPresent(Bool.self, forKey: .blurOnReminder) ?? false
    }
}

struct SittingDailyStats: Codable, Equatable {
    var dayKey: String
    var presentSeconds: TimeInterval = 0
    var manualRestCount = 0
    var automaticRestCount = 0
    var longestContinuousSeconds: TimeInterval?
    /// Nil means this day predates reminder-count tracking.
    var reminderCount: Int?
    var presentPeriods: [SittingPeriod] = []
    var awayPeriods: [SittingPeriod] = []
    var restPeriods: [SittingPeriod] = []
    var postureEventCount = 0
    var blurEventCount = 0

    private enum CodingKeys: String, CodingKey {
        case dayKey, presentSeconds, manualRestCount, automaticRestCount, longestContinuousSeconds, reminderCount
        case presentPeriods, awayPeriods, restPeriods, postureEventCount, blurEventCount
    }

    init(
        dayKey: String, presentSeconds: TimeInterval = 0, manualRestCount: Int = 0,
        automaticRestCount: Int = 0,
        longestContinuousSeconds: TimeInterval? = nil, reminderCount: Int? = 0
    ) {
        self.dayKey = dayKey
        self.presentSeconds = presentSeconds
        self.manualRestCount = manualRestCount
        self.automaticRestCount = automaticRestCount
        self.longestContinuousSeconds = longestContinuousSeconds
        self.reminderCount = reminderCount
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        dayKey = try values.decode(String.self, forKey: .dayKey)
        presentSeconds = try values.decode(TimeInterval.self, forKey: .presentSeconds)
        manualRestCount = try values.decode(Int.self, forKey: .manualRestCount)
        automaticRestCount = try values.decodeIfPresent(Int.self, forKey: .automaticRestCount) ?? 0
        longestContinuousSeconds = try values.decodeIfPresent(TimeInterval.self, forKey: .longestContinuousSeconds)
        reminderCount = try values.decodeIfPresent(Int.self, forKey: .reminderCount)
        presentPeriods = try values.decodeIfPresent([SittingPeriod].self, forKey: .presentPeriods) ?? []
        awayPeriods = try values.decodeIfPresent([SittingPeriod].self, forKey: .awayPeriods) ?? []
        restPeriods = try values.decodeIfPresent([SittingPeriod].self, forKey: .restPeriods) ?? []
        postureEventCount = try values.decodeIfPresent(Int.self, forKey: .postureEventCount) ?? 0
        blurEventCount = try values.decodeIfPresent(Int.self, forKey: .blurEventCount) ?? 0
    }
}

struct SittingPeriod: Codable, Equatable {
    var startedAt: Date
    var endedAt: Date
    var seconds: TimeInterval
    var postureEventCount = 0
    var blurEventCount = 0

    static func coalesced(
        _ periods: [SittingPeriod], maximumGap: TimeInterval, maximumOverlap: TimeInterval = .infinity
    ) -> [SittingPeriod] {
        var result: [SittingPeriod] = []
        for period in periods.sorted(by: { $0.startedAt < $1.startedAt }) {
            if let last = result.indices.last {
                let gap = period.startedAt.timeIntervalSince(result[last].endedAt)
                if gap <= maximumGap && gap >= -maximumOverlap {
                    result[last].endedAt = max(result[last].endedAt, period.endedAt)
                    result[last].seconds += period.seconds
                    result[last].postureEventCount += period.postureEventCount
                    result[last].blurEventCount += period.blurEventCount
                    continue
                }
            }
            result.append(period)
        }
        return result
    }
}

struct SittingSnapshot: Codable, Equatable {
    var settings = SittingSettings()
    var cycleSeconds: TimeInterval = 0
    var lastCreditedAt: Date?
    var isResting = false
    var restStartedAt: Date?
    var snoozeRemainingSeconds: TimeInterval?
    var reminderDue = false
    // Optional so snapshots written before this field was added still decode.
    var reminderAnnounced: Bool?
    var lastDailySummaryDayKey: String?
    var dailyStats: [String: SittingDailyStats] = [:]

    private enum CodingKeys: String, CodingKey {
        case settings, cycleSeconds, lastCreditedAt, isResting, restStartedAt, snoozeRemainingSeconds
        case reminderDue, reminderAnnounced, lastDailySummaryDayKey, dailyStats
    }

    init(settings: SittingSettings = SittingSettings()) {
        self.settings = settings
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        settings = try values.decode(SittingSettings.self, forKey: .settings)
        cycleSeconds = try values.decode(TimeInterval.self, forKey: .cycleSeconds)
        lastCreditedAt = try values.decodeIfPresent(Date.self, forKey: .lastCreditedAt)
        isResting = try values.decodeIfPresent(Bool.self, forKey: .isResting) ?? false
        restStartedAt = try values.decodeIfPresent(Date.self, forKey: .restStartedAt)
        snoozeRemainingSeconds = try values.decodeIfPresent(TimeInterval.self, forKey: .snoozeRemainingSeconds)
        reminderDue = try values.decode(Bool.self, forKey: .reminderDue)
        reminderAnnounced = try values.decodeIfPresent(Bool.self, forKey: .reminderAnnounced)
        lastDailySummaryDayKey = try values.decodeIfPresent(String.self, forKey: .lastDailySummaryDayKey)
        dailyStats = try values.decode([String: SittingDailyStats].self, forKey: .dailyStats)
    }
}

struct SittingPreviousDaySummary: Equatable {
    var presentSeconds: TimeInterval?
    var longestContinuousSeconds: TimeInterval?
    var reminderCount: Int?
}

struct SittingTime: Equatable {
    var uptime: TimeInterval
    var date: Date
}

struct SittingContext: Equatable {
    var cameraTrackingActive = false
    var screenActive = true
    var cameraAuthorized = false

    var canCount: Bool {
        cameraTrackingActive && screenActive && cameraAuthorized
    }
}

struct SittingDisplayState: Equatable {
    var isEnabled: Bool
    var isResting = false
    var restTargetRemainingSeconds: TimeInterval? = nil
    var presence: SittingPresence
    var canCount: Bool
    var cycleSeconds: TimeInterval
    var continuousPresenceSeconds: TimeInterval = 0
    var secondsUntilReminder: TimeInterval
    var todaySeconds: TimeInterval
    var todayLongestContinuousSeconds: TimeInterval? = nil
    var todayRestCount: Int
    var reminderDue: Bool

    var statusLocalizationKey: String {
        if isResting { return "sitting.menu.status.resting" }
        if !isEnabled { return "sitting.menu.status.disabled" }
        if !canCount { return "sitting.menu.status.paused" }
        if reminderDue { return "sitting.menu.status.due" }
        switch presence {
        case .present: return "sitting.menu.status.present"
        case .away: return "sitting.menu.status.away"
        case .unknown: return "sitting.menu.status.unknown"
        }
    }

    static func formatDuration(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds >= 0, seconds <= 1_000_000_000_000 else {
            return "--:--:--"
        }
        let totalSeconds = Int(seconds)
        return String(format: "%02d:%02d:%02d", totalSeconds / 3600, totalSeconds / 60 % 60, totalSeconds % 60)
    }
}
