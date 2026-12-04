import AVFoundation
import AppKit
import Foundation
import OSLog

extension AppDelegate {
    var sittingSettings: SittingSettings { sittingState.snapshot.settings }

    func currentSittingDisplayState() -> SittingDisplayState {
        sittingState.displayState(at: Date())
    }

    func todayFirstRecordedPresence() -> (date: Date?, earlierSecondsUnknown: Bool) {
        let key = DailyStats.dayKey(for: Date(), calendar: sittingState.calendar)
        guard let day = sittingState.snapshot.dailyStats[key] else { return (nil, false) }
        let recordedSeconds = day.presentPeriods.reduce(0) { $0 + $1.seconds }
        return (
            day.presentPeriods.first?.startedAt,
            day.presentSeconds - recordedSeconds > 1
        )
    }

    func toggleSittingRest() {
        sendSittingAction(sittingState.snapshot.isResting ? .endRest(sittingTime()) : .startRest(sittingTime()))
    }

    private func sittingTime() -> SittingTime {
        SittingTime(uptime: ProcessInfo.processInfo.systemUptime, date: Date())
    }

    func loadSittingSnapshot() {
        do {
            sittingState = SittingFeature.State(snapshot: try sittingStore.load())
            sittingSnapshotLoaded = true
        } catch {
            // Never overwrite unreadable history with an empty snapshot.
            sittingStorageAvailable = false
            sittingState.snapshot.settings.isEnabled = false
            sittingStorageError = error.localizedDescription
        }
    }

    func setupSittingUI() {
        sittingReminderWindow.statusProvider = { [weak self] in
            self?.currentSittingDisplayState()
        }
        menuBarManager.onSittingToggle = { [weak self] in
            guard let self else { return }
            var settings = self.sittingSettings
            settings.isEnabled.toggle()
            self.updateSittingSettings(settings)
        }
        menuBarManager.onSittingConfirmRest = { [weak self] in
            self?.toggleSittingRest()
        }
        menuBarManager.onSittingSnooze = { [weak self] duration in
            guard let self else { return }
            self.sendSittingAction(.snooze(duration, self.sittingTime()))
        }
        menuBarManager.onSittingIntervalChange = { [weak self] duration in
            guard let self else { return }
            var settings = self.sittingSettings
            settings.reminderInterval = duration
            self.updateSittingSettings(settings)
        }
        sittingReminderWindow.onConfirmRest = { [weak self] in
            self?.toggleSittingRest()
        }
        sittingReminderWindow.onSnooze = { [weak self] duration in
            guard let self else { return }
            self.sendSittingAction(.snooze(duration, self.sittingTime()))
        }
        sittingReminderWindow.onDismiss = { [weak self] in
            guard let self else { return }
            self.sendSittingAction(.dismissReminder(self.sittingTime()))
        }
        sittingReminderWindow.onEndRest = { [weak self] in
            self?.toggleSittingRest()
        }
        sittingReminderWindow.onContinueRest = { [weak self] in
            guard let self else { return }
            self.sendSittingAction(.dismissRestPrompt(self.sittingTime()))
        }
        menuBarManager.updateSittingSettings(sittingSettings)
        menuBarManager.updateSittingStatus(sittingState.displayState(at: Date()))
        if sittingState.snapshot.isResting {
            sittingReminderWindow.showRestControls()
        }
        showSittingStorageErrorIfNeeded()
    }

    func startSittingTimer() {
        guard sittingTimer == nil else { return }
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            guard let self else { return }
            MainActor.assumeIsolated { self.tickSitting() }
        }
        // Keep counting while the menu bar menu or a modal panel tracks input.
        RunLoop.main.add(timer, forMode: .common)
        sittingTimer = timer
    }

    func stopSittingTimer() {
        sittingTimer?.invalidate()
        sittingTimer = nil
    }

    func syncSittingContext() {
        let canUseCamera = trackingStore.withState {
            $0.activeSource == .camera && $0.effectiveAppState == .monitoring
        }
        let context =
            sittingContextOverride?()
            ?? SittingContext(
                cameraTrackingActive: canUseCamera && cameraDetector.isActive,
                screenActive: sittingScreenActive,
                cameraAuthorized: AVCaptureDevice.authorizationStatus(for: .video) == .authorized
            )
        guard context != sittingState.context else { return }
        _ = presenceDetector.reset()
        lastPresenceObservationUptime = nil
        lastPresenceObservationDate = nil
        sendSittingAction(.contextChanged(context, sittingTime()))
    }

    func handlePresenceObservation(detected: Bool, seatPoint: CGPoint? = nil, uptime: TimeInterval) {
        syncSittingContext()
        guard sittingState.context.canCount, sittingState.snapshot.settings.isEnabled else { return }
        let now = sittingTime()
        expireStalePresence(at: now)
        // A Vision result queued before a stalled main run loop is no longer
        // evidence that the user is currently in front of the camera.
        guard now.uptime - uptime <= 2,
            uptime >= (lastPresenceObservationUptime ?? uptime)
        else { return }
        if !sittingState.snapshot.isResting {
            seatPositionTracker.observeUsualPosition(
                seatPoint, uptime: uptime,
                stablePresence: sittingState.presence == .present
                    && sittingState.continuousPresenceSeconds >= 10)
        }
        lastPresenceObservationUptime = uptime
        lastPresenceObservationDate = now.date
        let presence = presenceDetector.observe(
            detected: detected
                && (!sittingState.snapshot.isResting
                    || seatPositionTracker.matchesRestPosition(seatPoint)),
            uptime: uptime,
            awayThreshold: sittingSettings.awayThreshold
        )
        if let presence {
            // Frame time establishes detection stability. Deliver the state
            // change at receipt time: a timer tick may already have advanced
            // the reducer past the frame's timestamp while Vision was working.
            sendSittingAction(.presenceChanged(presence, sittingTime()))
        }
    }

    private func tickSitting() {
        syncSittingContext()
        let now = sittingTime()
        expireStalePresence(at: now)
        sendSittingAction(.tick(now))
    }

    func expireStalePresence(at time: SittingTime) {
        guard let last = lastPresenceObservationUptime,
            time.uptime - last > 2
                || lastPresenceObservationDate.map { time.date.timeIntervalSince($0) > 2 } == true
        else { return }
        _ = presenceDetector.reset()
        lastPresenceObservationUptime = nil
        lastPresenceObservationDate = nil
        sendSittingAction(.presenceChanged(.unknown, time))
    }

    func updateSittingSettings(_ settings: SittingSettings) {
        guard sittingStorageAvailable else {
            showSittingStorageErrorIfNeeded()
            return
        }
        var settings = settings
        settings.reminderInterval = min(max(settings.reminderInterval, 5 * 60), 3 * 60 * 60)
        settings.awayThreshold = min(max(settings.awayThreshold, 1), 30)
        settings.longAwayResetInterval = min(max(settings.longAwayResetInterval, 60), 180 * 60)
        let wasEnabled = sittingSettings.isEnabled
        sendSittingAction(.settingsChanged(settings, sittingTime()))
        if wasEnabled != settings.isEnabled {
            _ = presenceDetector.reset()
            lastPresenceObservationUptime = nil
            lastPresenceObservationDate = nil
        }
        menuBarManager.updateSittingSettings(settings)
    }

    func flushSittingSnapshot() {
        guard sittingSnapshotLoaded, sittingStorageAvailable else { return }
        sendSittingAction(.contextChanged(SittingContext(), sittingTime()))
        do {
            try sittingStore.save(sittingState.snapshot)
        } catch {
            suspendSittingAfterStorageFailure(error)
        }
    }

    func sendSittingAction(_ action: SittingFeature.Action) {
        if case .startRest(let time) = action {
            seatPositionTracker.beginRest(uptime: time.uptime)
        }
        if case .presenceChanged(let presence, _) = action {
            Logger(subsystem: Bundle.main.bundleIdentifier ?? "Dorso", category: "SittingPresence")
                .info("Presence changed to \(presence.rawValue, privacy: .public)")
        }
        sittingState.calendar = .current
        let wasResting = sittingState.snapshot.isResting
        let effects = SittingFeature.reduce(state: &sittingState, action: action)
        if wasResting && !sittingState.snapshot.isResting {
            seatPositionTracker.endRest()
            sittingReminderWindow.hide()
        }
        for effect in effects {
            switch effect {
            case .persist:
                guard sittingStorageAvailable else { continue }
                do {
                    try sittingStore.save(sittingState.snapshot)
                } catch {
                    suspendSittingAfterStorageFailure(error)
                    return
                }
            case .refreshUI:
                menuBarManager.updateSittingStatus(sittingState.displayState(at: Date()))
            case .showReminder:
                Logger(subsystem: Bundle.main.bundleIdentifier ?? "Dorso", category: "SittingPresence")
                    .info(
                        "Sitting reminder shown after \(self.sittingState.continuousPresenceSeconds) seconds of continuous presence; cycle \(self.sittingState.snapshot.cycleSeconds) seconds"
                    )
                sittingReminderWindow.show(
                    settings: sittingSettings,
                    previousDaySummary: sittingState.previousDaySummaryForCurrentReminder)
            case .hideReminder:
                sittingReminderWindow.hide()
            case .sendNotification:
                sittingNotificationManager.sendReminder(
                    settings: sittingSettings,
                    body: sittingReminderWindow.currentReminderBody)
            case .cancelNotification:
                sittingNotificationManager.cancelReminder()
            case .playSound:
                sittingNotificationManager.playSound()
            case .showRestPrompt(let reason):
                sittingReminderWindow.showRestControls(reason: reason)
            case .hideRestPrompt:
                if sittingState.snapshot.isResting {
                    sittingReminderWindow.showRestControls()
                } else {
                    sittingReminderWindow.hide()
                }
            }
        }
        if !wasResting && sittingState.snapshot.isResting {
            sittingReminderWindow.showRestControls()
        }
    }

    private func suspendSittingAfterStorageFailure(_ error: Error) {
        sittingStorageAvailable = false
        sittingStorageError = error.localizedDescription
        sittingState.snapshot.settings.isEnabled = false
        sittingState.presence = .unknown
        sittingState.reminderVisible = false
        sittingState.restPromptVisible = false
        sittingState.reminderDismissed = true
        _ = presenceDetector.reset()
        lastPresenceObservationUptime = nil
        lastPresenceObservationDate = nil
        sittingReminderWindow.hide()
        // The storage error alert runs modally; do not wait for the periodic
        // blur timer to make the screen readable again.
        clearBlur()
        sittingNotificationManager.cancelReminder()
        menuBarManager.updateSittingSettings(sittingSettings)
        menuBarManager.updateSittingStatus(sittingState.displayState(at: Date()))
        showSittingStorageErrorIfNeeded()
    }

    private func showSittingStorageErrorIfNeeded() {
        guard let error = sittingStorageError, !sittingStorageErrorShown else { return }
        sittingStorageErrorShown = true
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L("sitting.storage.error.title")
        alert.informativeText = L(
            "sitting.storage.error.body", SittingStore.defaultFileURL().path, error)
        alert.addButton(withTitle: L("sitting.storage.error.ok"))
        alert.runModal()
    }
}
