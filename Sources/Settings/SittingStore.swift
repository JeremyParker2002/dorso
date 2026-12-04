import Foundation

/// Keeps sitting reminders separate from Dorso's posture analytics.
struct SittingStore {
    private let fileURL: URL
    private let fileManager: FileManager

    init(fileURL: URL? = nil, fileManager: FileManager = .default) {
        self.fileManager = fileManager
        self.fileURL = fileURL ?? Self.defaultFileURL(fileManager: fileManager)
    }

    func load() throws -> SittingSnapshot {
        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return SittingSnapshot()
        }

        var snapshot = try JSONDecoder().decode(SittingSnapshot.self, from: data)
        try validate(snapshot)
        for key in Array(snapshot.dailyStats.keys) {
            guard var stats = snapshot.dailyStats[key] else { continue }
            stats.presentPeriods = SittingPeriod.coalesced(
                stats.presentPeriods, maximumGap: 0.25, maximumOverlap: 0.25)
            stats.awayPeriods = SittingPeriod.coalesced(
                stats.awayPeriods, maximumGap: 0.25, maximumOverlap: 0.25)
            stats.restPeriods = SittingPeriod.coalesced(
                stats.restPeriods, maximumGap: 0.25, maximumOverlap: 0.25)
            snapshot.dailyStats[key] = stats
        }
        return snapshot
    }

    func save(_ snapshot: SittingSnapshot) throws {
        try validate(snapshot)
        let directory = fileURL.deletingLastPathComponent()
        try fileManager.createDirectory(
            at: directory,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        try fileManager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)

        let data = try JSONEncoder().encode(snapshot)
        try data.write(to: fileURL, options: .atomic)
        try fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
    }

    private func validate(_ snapshot: SittingSnapshot) throws {
        // This is far beyond plausible use, but keeps menu duration conversion
        // and future arithmetic within a safe range for malformed local JSON.
        let maximumSeconds: TimeInterval = 1_000_000_000_000
        let intervals = [
            snapshot.settings.reminderInterval,
            snapshot.settings.awayThreshold,
            snapshot.settings.longAwayResetInterval,
        ]
        guard intervals.allSatisfy({ $0.isFinite && $0 > 0 && $0 <= maximumSeconds }),
            snapshot.cycleSeconds.isFinite,
            snapshot.cycleSeconds >= 0,
            snapshot.cycleSeconds <= maximumSeconds,
            snapshot.lastCreditedAt?.timeIntervalSinceReferenceDate.isFinite ?? true,
            snapshot.restStartedAt?.timeIntervalSinceReferenceDate.isFinite ?? true
        else { throw CocoaError(.fileReadCorruptFile) }

        if let snooze = snapshot.snoozeRemainingSeconds {
            guard snooze.isFinite, snooze >= 0, snooze <= maximumSeconds else {
                throw CocoaError(.fileReadCorruptFile)
            }
        }
        for stats in snapshot.dailyStats.values {
            guard stats.presentSeconds.isFinite,
                stats.presentSeconds >= 0,
                stats.presentSeconds <= maximumSeconds,
                stats.longestContinuousSeconds.map { $0.isFinite && $0 >= 0 && $0 <= maximumSeconds } ?? true,
                stats.manualRestCount >= 0,
                stats.manualRestCount < Int.max,
                stats.automaticRestCount >= 0,
                stats.automaticRestCount < Int.max,
                stats.automaticRestCount <= Int.max - stats.manualRestCount,
                stats.reminderCount.map { $0 >= 0 && $0 < Int.max } ?? true,
                stats.postureEventCount >= 0,
                stats.blurEventCount >= 0,
                (stats.presentPeriods + stats.awayPeriods + stats.restPeriods).allSatisfy({
                    $0.seconds.isFinite && $0.seconds >= 0 && $0.seconds <= maximumSeconds
                        && $0.startedAt.timeIntervalSinceReferenceDate.isFinite
                        && $0.endedAt.timeIntervalSinceReferenceDate.isFinite
                        && $0.endedAt >= $0.startedAt
                        && $0.postureEventCount >= 0 && $0.blurEventCount >= 0
                })
            else { throw CocoaError(.fileReadCorruptFile) }
        }
    }

    static func defaultFileURL(fileManager: FileManager = .default) -> URL {
        let supportDirectory =
            fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.homeDirectoryForCurrentUser.appendingPathComponent(
                "Library/Application Support", isDirectory: true)
        return
            supportDirectory
            .appendingPathComponent("Dorso", isDirectory: true)
            .appendingPathComponent("sitting.json")
    }
}
