import CoreGraphics
import Foundation

/// A camera-relative proxy for the user's usual position before a rest.
/// It cannot identify a person or prove that they are sitting.
struct SeatPositionTracker {
    private var observedPoint: CGPoint?
    private var observedAt: TimeInterval?
    private var restReference: CGPoint?

    mutating func observeUsualPosition(_ point: CGPoint?, uptime: TimeInterval, stablePresence: Bool) {
        guard stablePresence, let point else { return }
        if let observedPoint {
            self.observedPoint = CGPoint(
                x: observedPoint.x * 0.9 + point.x * 0.1,
                y: observedPoint.y * 0.9 + point.y * 0.1)
        } else {
            observedPoint = point
        }
        observedAt = uptime
    }

    mutating func beginRest(uptime: TimeInterval) {
        restReference =
            observedAt.map { uptime - $0 <= 5 && uptime >= $0 } == true
            ? observedPoint : nil
    }

    mutating func endRest() {
        restReference = nil
    }

    func matchesRestPosition(_ point: CGPoint?) -> Bool {
        guard let point, let restReference else { return false }
        return abs(point.x - restReference.x) <= 0.12
            && abs(point.y - restReference.y) <= 0.15
    }
}
