import Foundation

enum SittingHistoryPresentation {
    // A work session can include a short trip away from the desk.
    static func workSessions(_ day: SittingDailyStats) -> [SittingPeriod] {
        SittingPeriod.coalesced(day.presentPeriods, maximumGap: 5 * 60)
            .filter { $0.seconds >= 30 }
    }

    // Brief detector flicker is not shown as a trip away.
    static func awayEpisodes(_ day: SittingDailyStats) -> [SittingPeriod] {
        SittingPeriod.coalesced(day.awayPeriods, maximumGap: 5)
            .filter { $0.seconds >= 30 }
    }

    static func breaks(_ day: SittingDailyStats) -> [SittingPeriod] {
        SittingPeriod.coalesced(day.restPeriods, maximumGap: 5)
    }
}
