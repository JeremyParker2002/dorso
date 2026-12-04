import AppKit

/// Observes screen lock/unlock and sleep/wake events
final class ScreenLockObserver {

    private var lockObserver: NSObjectProtocol?
    private var unlockObserver: NSObjectProtocol?
    private var sleepObserver: NSObjectProtocol?
    private var wakeObserver: NSObjectProtocol?
    private var systemSleepObserver: NSObjectProtocol?
    private var systemWakeObserver: NSObjectProtocol?
    private var isLocked = false
    private var isScreenAsleep = false
    private var isSystemAsleep = false

    var onScreenLocked: (() -> Void)?
    var onScreenUnlocked: (() -> Void)?

    var isObserving: Bool {
        lockObserver != nil
    }

    // MARK: - Public API

    func startObserving() {
        guard !isObserving else { return }

        let dnc = DistributedNotificationCenter.default()

        lockObserver = dnc.addObserver(
            forName: NSNotification.Name("com.apple.screenIsLocked"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.updateActivity(isLocked: true)
        }

        unlockObserver = dnc.addObserver(
            forName: NSNotification.Name("com.apple.screenIsUnlocked"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.updateActivity(isLocked: false, alwaysNotifyUnlock: true)
        }

        // Screen sleep/wake: handles cases where the display sleeps without
        // an explicit lock (e.g. energy saver, lid close without password).
        let wnc = NSWorkspace.shared.notificationCenter

        sleepObserver = wnc.addObserver(
            forName: NSWorkspace.screensDidSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.updateActivity(isScreenAsleep: true)
        }

        wakeObserver = wnc.addObserver(
            forName: NSWorkspace.screensDidWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.updateActivity(isScreenAsleep: false)
        }

        systemSleepObserver = wnc.addObserver(
            forName: NSWorkspace.willSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.updateActivity(isSystemAsleep: true)
        }

        systemWakeObserver = wnc.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.updateActivity(isSystemAsleep: false)
        }
    }

    private func updateActivity(
        isLocked: Bool? = nil,
        isScreenAsleep: Bool? = nil,
        isSystemAsleep: Bool? = nil,
        alwaysNotifyUnlock: Bool = false
    ) {
        let wasInactive = self.isLocked || self.isScreenAsleep || self.isSystemAsleep
        if let isLocked { self.isLocked = isLocked }
        if let isScreenAsleep { self.isScreenAsleep = isScreenAsleep }
        if let isSystemAsleep { self.isSystemAsleep = isSystemAsleep }
        let isInactive = self.isLocked || self.isScreenAsleep || self.isSystemAsleep
        if !wasInactive && isInactive {
            onScreenLocked?()
        } else if !isInactive && (wasInactive || alwaysNotifyUnlock) {
            onScreenUnlocked?()
        }
    }

    func stopObserving() {
        let dnc = DistributedNotificationCenter.default()

        if let observer = lockObserver {
            dnc.removeObserver(observer)
            lockObserver = nil
        }

        if let observer = unlockObserver {
            dnc.removeObserver(observer)
            unlockObserver = nil
        }

        let wnc = NSWorkspace.shared.notificationCenter

        if let observer = sleepObserver {
            wnc.removeObserver(observer)
            sleepObserver = nil
        }

        if let observer = wakeObserver {
            wnc.removeObserver(observer)
            wakeObserver = nil
        }
        if let observer = systemSleepObserver {
            wnc.removeObserver(observer)
            systemSleepObserver = nil
        }
        if let observer = systemWakeObserver {
            wnc.removeObserver(observer)
            systemWakeObserver = nil
        }
        isLocked = false
        isScreenAsleep = false
        isSystemAsleep = false
    }

    deinit {
        stopObserving()
    }
}
