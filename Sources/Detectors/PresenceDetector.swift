import Foundation

/// A camera observation is evidence of presence, not proof of identity or sitting.
struct PresenceDetector {
    private(set) var state: SittingPresence = .unknown
    private var detectedSince: TimeInterval?
    private var missingSince: TimeInterval?
    private var lastObservationUptime: TimeInterval?

    private let maximumObservationGap: TimeInterval = 2

    mutating func observe(
        detected: Bool,
        uptime: TimeInterval,
        awayThreshold: TimeInterval,
        presentThreshold: TimeInterval = 1
    ) -> SittingPresence? {
        let observationInterrupted =
            lastObservationUptime.map {
                uptime < $0 || uptime - $0 > maximumObservationGap
            } ?? false
        if observationInterrupted {
            detectedSince = nil
            missingSince = nil
        }
        lastObservationUptime = uptime

        let next: SittingPresence
        if detected {
            missingSince = nil
            if detectedSince == nil { detectedSince = uptime }
            if uptime - (detectedSince ?? uptime) >= presentThreshold {
                next = .present
            } else {
                // Keep a confirmed absence until a return is stable. A recent
                // observation gap still invalidates the absence immediately.
                next = state == .away && !observationInterrupted ? .away : .unknown
            }
        } else {
            detectedSince = nil
            if missingSince == nil { missingSince = uptime }
            next = uptime - (missingSince ?? uptime) >= awayThreshold ? .away : .unknown
        }

        guard next != state else { return nil }
        state = next
        return next
    }

    mutating func reset() -> SittingPresence? {
        detectedSince = nil
        missingSince = nil
        lastObservationUptime = nil
        guard state != .unknown else { return nil }
        state = .unknown
        return .unknown
    }
}
