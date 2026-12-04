import AppKit
import OSLog
import SwiftUI
import UserNotifications

@MainActor
final class SittingReminderWindowController: NSObject, NSWindowDelegate {
    var onConfirmRest: (() -> Void)?
    var onSnooze: ((TimeInterval) -> Void)?
    var onDismiss: (() -> Void)?
    var onEndRest: (() -> Void)?
    var onContinueRest: (() -> Void)?
    var statusProvider: (() -> SittingDisplayState?)?

    private var panel: NSPanel?
    private var showingRestControls = false
    private var copyPicker = SittingReminderCopyPicker()
    private(set) var currentReminderBody = L("sitting.reminder.body")

    func show(settings: SittingSettings, previousDaySummary: SittingPreviousDaySummary?) {
        showingRestControls = false
        let messageKey = copyPicker.nextKey()
        currentReminderBody = L(messageKey)
        if let previousDaySummary {
            currentReminderBody +=
                " "
                + L(
                    "sitting.summary.notification",
                    summaryDuration(previousDaySummary.presentSeconds),
                    summaryDuration(previousDaySummary.longestContinuousSeconds),
                    previousDaySummary.reminderCount.map(String.init) ?? L("sitting.summary.unrecorded"),
                    L("sitting.summary.today"))
        }
        let panel = makePanel()
        panel.standardWindowButton(.closeButton)?.isHidden = false
        panel.setContentSize(NSSize(width: 360, height: previousDaySummary == nil ? 190 : 390))
        panel.title = L("sitting.reminder.title")
        panel.contentView = NSHostingView(
            rootView: SittingReminderView(
                messageKey: messageKey,
                previousDaySummary: previousDaySummary,
                status: { [weak self] in self?.statusProvider?() },
                confirm: { [weak self] in self?.onConfirmRest?() },
                snooze: { [weak self] duration in self?.onSnooze?(duration) }
            ))
        present(panel)
    }

    func showRestControls(reason: SittingFeature.RestPromptReason? = nil) {
        showingRestControls = true
        let panel = makePanel()
        panel.standardWindowButton(.closeButton)?.isHidden = true
        panel.setContentSize(NSSize(width: 360, height: 190))
        let titleKey = reason == nil ? "sitting.restControls.title" : "sitting.restPrompt.returned.title"
        let bodyKey: String
        switch reason {
        case .returned:
            bodyKey = "sitting.restPrompt.returned.body"
        case .stillPresent:
            bodyKey = "sitting.restPrompt.stillPresent.body"
        case nil:
            bodyKey = "sitting.restControls.body"
        }
        panel.title = "Dorso"
        panel.contentView = NSHostingView(
            rootView: SittingRestControlsView(
                titleKey: titleKey,
                bodyKey: bodyKey,
                status: { [weak self] in self?.statusProvider?() },
                endRest: { [weak self] in self?.onEndRest?() },
                continueRest: { [weak self] in self?.onContinueRest?() }
            ))
        present(panel)
    }

    private func makePanel() -> NSPanel {
        if panel == nil {
            let panel = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: 360, height: 190),
                styleMask: [.titled, .closable, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            panel.isReleasedWhenClosed = false
            panel.hidesOnDeactivate = false
            panel.delegate = self
            panel.level = .aboveFullscreen
            // Move new reminder panels into the user's active Space, including
            // a browser's full-screen Space, and allow joining other apps.
            panel.collectionBehavior = [.moveToActiveSpace, .canJoinAllApplications]
            panel.center()
            self.panel = panel
        }
        return panel!
    }

    private func present(_ panel: NSPanel) {
        panel.makeKeyAndOrderFront(nil)
        panel.orderFrontRegardless()
    }

    func hide() {
        panel?.orderOut(nil)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        !showingRestControls
    }

    func windowWillClose(_ notification: Notification) {
        if !showingRestControls { onDismiss?() }
    }
}

private struct SittingRestControlsView: View {
    let titleKey: String
    let bodyKey: String
    let status: () -> SittingDisplayState?
    let endRest: () -> Void
    let continueRest: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Label(
                L(titleKey),
                systemImage: bodyKey == "sitting.restControls.body" ? "figure.walk" : "exclamationmark.circle"
            )
            .font(.headline)
            Text(L(bodyKey))
                .fixedSize(horizontal: false, vertical: true)
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                if let remaining = status()?.restTargetRemainingSeconds {
                    Text(
                        remaining > 0
                            ? L("sitting.restTarget.remaining", SittingDisplayState.formatDuration(remaining))
                            : L("sitting.restTarget.complete")
                    )
                    .font(.subheadline)
                }
            }
            HStack {
                Button(L("sitting.menu.endRest"), action: endRest)
                    .buttonStyle(.borderedProminent)
                Spacer()
                if bodyKey != "sitting.restControls.body" {
                    Button(L("sitting.restPrompt.continue"), action: continueRest)
                }
            }
        }
        .padding(20)
        .frame(width: 360)
    }
}

private struct SittingReminderView: View {
    let messageKey: String
    let previousDaySummary: SittingPreviousDaySummary?
    let status: () -> SittingDisplayState?
    let confirm: () -> Void
    let snooze: (TimeInterval) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Label(L("sitting.reminder.title"), systemImage: "figure.stand")
                .font(.headline)
            Text(L(messageKey))
                .fixedSize(horizontal: false, vertical: true)
            if let previousDaySummary {
                Divider()
                VStack(alignment: .leading, spacing: 5) {
                    Text(L("sitting.summary.title"))
                        .font(.subheadline.weight(.semibold))
                    Text(L("sitting.summary.present", summaryDuration(previousDaySummary.presentSeconds)))
                    Text(L("sitting.summary.longest", summaryDuration(previousDaySummary.longestContinuousSeconds)))
                    Text(
                        L(
                            "sitting.summary.reminders",
                            previousDaySummary.reminderCount.map(String.init) ?? L("sitting.summary.unrecorded")))
                    Text(L("sitting.summary.today"))
                        .padding(.top, 3)
                }
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
            }
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                if let state = status() {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(L("sitting.reminder.cycle", SittingDisplayState.formatDuration(state.cycleSeconds)))
                        Text(
                            L(
                                "sitting.reminder.continuous",
                                SittingDisplayState.formatDuration(state.continuousPresenceSeconds)))
                    }
                    .font(.subheadline)
                }
            }
            HStack {
                Button(L("sitting.menu.startRest"), action: confirm)
                    .buttonStyle(.borderedProminent)
                Spacer()
                Button(L("sitting.reminder.snooze", 5)) { snooze(5 * 60) }
                Button(L("sitting.reminder.snooze", 10)) { snooze(10 * 60) }
            }
        }
        .padding(20)
        .frame(width: 360)
    }
}

private func summaryDuration(_ seconds: TimeInterval?) -> String {
    seconds.map(SittingDisplayState.formatDuration) ?? L("sitting.summary.unrecorded")
}

@MainActor
final class SittingNotificationManager: NSObject, UNUserNotificationCenterDelegate {
    private let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "Dorso", category: "SittingNotification")
    private var generation = 0
    private var currentIdentifier: String?

    func sendReminder(settings: SittingSettings, body: String) {
        guard settings.notificationsEnabled else { return }
        generation += 1
        let requestGeneration = generation
        let identifier = UUID().uuidString
        currentIdentifier = identifier
        let title = L("sitting.reminder.title")
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.getNotificationSettings { [weak self] notificationSettings in
            let status = notificationSettings.authorizationStatus
            Task { @MainActor [weak self] in
                guard let self, self.generation == requestGeneration else { return }
                switch status {
                case .authorized, .provisional, .ephemeral:
                    self.enqueue(
                        identifier: identifier, title: title, body: body,
                        generation: requestGeneration)
                case .notDetermined:
                    let granted: Bool
                    do {
                        granted = try await UNUserNotificationCenter.current()
                            .requestAuthorization(options: [.alert])
                    } catch {
                        self.logger.error(
                            "Notification authorization failed: \(error.localizedDescription, privacy: .public)")
                        return
                    }
                    guard granted, self.generation == requestGeneration else { return }
                    self.enqueue(
                        identifier: identifier, title: title, body: body,
                        generation: requestGeneration)
                case .denied:
                    self.logger.warning("Notification permission denied in macOS settings")
                @unknown default:
                    self.logger.warning("Unknown notification authorization status")
                }
            }
        }
    }

    func cancelReminder() {
        generation += 1
        guard let identifier = currentIdentifier else { return }
        currentIdentifier = nil
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
        center.removeDeliveredNotifications(withIdentifiers: [identifier])
    }

    private func enqueue(
        identifier: String, title: String, body: String,
        generation requestGeneration: Int
    ) {
        let center = UNUserNotificationCenter.current()
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
        center.add(request) { [weak self] error in
            Task { @MainActor [weak self] in
                if let error {
                    self?.logger.error("Notification delivery failed: \(error.localizedDescription, privacy: .public)")
                }
                guard self?.generation != requestGeneration else { return }
                let currentCenter = UNUserNotificationCenter.current()
                currentCenter.removePendingNotificationRequests(withIdentifiers: [identifier])
                currentCenter.removeDeliveredNotifications(withIdentifiers: [identifier])
            }
        }
    }

    func playSound() {
        guard let sound = NSSound(named: NSSound.Name("Glass")), sound.play() else {
            logger.warning("Sitting reminder sound could not be played")
            return
        }
        logger.info("Sitting reminder sound played")
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list])
    }
}
