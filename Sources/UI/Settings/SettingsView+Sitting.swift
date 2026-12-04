import SwiftUI

extension SettingsView {
    var sittingCard: some View {
        SettingsCard(icon: "timer", title: L("sitting.settings.title")) {
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                let isResting = appDelegate.currentSittingDisplayState().isResting
                Button(L(isResting ? "sitting.menu.endRest" : "sitting.menu.startRest")) {
                    appDelegate.toggleSittingRest()
                }
                .font(.system(size: 11))
                .disabled(!sittingEnabled && !isResting)
            }
        } content: {
            VStack(alignment: .leading, spacing: 8) {
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    sittingSummary(appDelegate.currentSittingDisplayState())
                }

                CompactToggle(
                    title: L("sitting.menu.enabled"),
                    helpText: L("sitting.reminder.body"),
                    isOn: $sittingEnabled
                )
                .onChange(of: sittingEnabled) { newValue in
                    updateSittingSetting { $0.isEnabled = newValue }
                }

                HStack(spacing: 8) {
                    Text(L("sitting.settings.interval"))
                        .font(.system(size: 12))
                    Spacer()
                    TextField("", text: $sittingIntervalInput)
                        .accessibilityLabel(L("sitting.settings.interval"))
                        .textFieldStyle(.roundedBorder)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 56)
                        .focused($sittingIntervalInputFocused)
                        .onSubmit { commitSittingIntervalInput() }
                    Button(L("sitting.settings.apply")) {
                        commitSittingIntervalInput()
                    }
                    .font(.system(size: 11))
                    Stepper(
                        "",
                        onIncrement: { adjustSittingInterval(by: 1) },
                        onDecrement: { adjustSittingInterval(by: -1) }
                    )
                    .labelsHidden()
                    .accessibilityLabel(L("sitting.settings.interval"))
                    .accessibilityValue(String(sittingIntervalMinutes))
                }
                .disabled(!sittingEnabled)

                DisclosureGroup(isExpanded: $sittingDetailsExpanded) {
                    sittingDetails
                        .padding(.top, 6)
                } label: {
                    Text(L("sitting.settings.details"))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func updateSittingSetting(_ change: (inout SittingSettings) -> Void) {
        var settings = appDelegate.sittingSettings
        change(&settings)
        guard settings != appDelegate.sittingSettings else { return }
        appDelegate.updateSittingSettings(settings)
    }

    func syncSittingSettingsFromApp() {
        let settings = appDelegate.sittingSettings
        if sittingEnabled != settings.isEnabled { sittingEnabled = settings.isEnabled }
        if sittingSoundEnabled != settings.soundEnabled { sittingSoundEnabled = settings.soundEnabled }
        if sittingNotificationsEnabled != settings.notificationsEnabled {
            sittingNotificationsEnabled = settings.notificationsEnabled
        }
        if sittingBlurOnReminder != settings.blurOnReminder {
            sittingBlurOnReminder = settings.blurOnReminder
        }
        let awayMinutes = Int(settings.longAwayResetInterval / 60)
        if sittingAwayResetMinutes != awayMinutes { sittingAwayResetMinutes = awayMinutes }
        guard !sittingIntervalInputFocused else { return }
        let minutes = Int(settings.reminderInterval / 60)
        if sittingIntervalMinutes != minutes { sittingIntervalMinutes = minutes }
        let text = String(minutes)
        if sittingIntervalInput != text { sittingIntervalInput = text }
    }

    private func commitSittingIntervalInput() {
        let validMinutes = intervalMinutesFromInput()
        sittingIntervalMinutes = validMinutes
        sittingIntervalInput = String(validMinutes)
        updateSittingSetting { $0.reminderInterval = TimeInterval(validMinutes * 60) }
    }

    private func adjustSittingInterval(by step: Int) {
        let validMinutes = min(max(intervalMinutesFromInput() + step, 5), 180)
        sittingIntervalMinutes = validMinutes
        sittingIntervalInput = String(validMinutes)
        updateSittingSetting { $0.reminderInterval = TimeInterval(validMinutes * 60) }
    }

    private func intervalMinutesFromInput() -> Int {
        let text = sittingIntervalInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let minutes = Int(text) else { return sittingIntervalMinutes }
        return min(max(minutes, 5), 180)
    }

    private var awayResetOptions: [Int] {
        Array(Set([5, 10, 15, 30, 60, sittingAwayResetMinutes])).sorted()
    }

    private var sittingDetails: some View {
        VStack(alignment: .leading, spacing: 8) {
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                let status = appDelegate.currentSittingDisplayState()
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(
                            L("sitting.settings.summary.today", SittingDisplayState.formatDuration(status.todaySeconds))
                        )
                        Spacer()
                        Text(
                            L(
                                "sitting.settings.summary.longest",
                                status.todayLongestContinuousSeconds.map(SittingDisplayState.formatDuration)
                                    ?? "--:--:--"))
                    }
                    Text(L("sitting.settings.summary.restCount", status.todayRestCount))
                    let first = appDelegate.todayFirstRecordedPresence()
                    Text(
                        L(
                            "sitting.settings.firstRecorded",
                            first.date?.formatted(date: .omitted, time: .shortened) ?? "--:--"))
                    if first.earlierSecondsUnknown {
                        Text(L("sitting.settings.firstRecorded.partial"))
                            .foregroundStyle(.secondary)
                    }
                }
                .font(.system(size: 11))
            }
            Button(L("sitting.settings.openHistory")) { appDelegate.showAnalytics() }

            HStack(spacing: 8) {
                Text(L("sitting.settings.awayReset"))
                    .font(.system(size: 12))
                Spacer()
                Picker("", selection: $sittingAwayResetMinutes) {
                    ForEach(awayResetOptions, id: \.self) { minutes in
                        Text(L("sitting.settings.minutesOption", minutes)).tag(minutes)
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .accessibilityLabel(L("sitting.settings.awayReset"))
                .frame(width: 96)
            }
            .disabled(!sittingEnabled)
            .onChange(of: sittingAwayResetMinutes) { minutes in
                updateSittingSetting { $0.longAwayResetInterval = TimeInterval(minutes * 60) }
            }

            HStack(spacing: 0) {
                CompactToggle(
                    title: L("sitting.settings.sound"),
                    helpText: L("sitting.settings.sound"),
                    isOn: $sittingSoundEnabled
                )
                .frame(maxWidth: .infinity, alignment: .leading)
                .onChange(of: sittingSoundEnabled) { newValue in
                    updateSittingSetting { $0.soundEnabled = newValue }
                }

                CompactToggle(
                    title: L("sitting.settings.notifications"),
                    helpText: L("sitting.settings.notifications"),
                    isOn: $sittingNotificationsEnabled
                )
                .frame(maxWidth: .infinity, alignment: .leading)
                .onChange(of: sittingNotificationsEnabled) { newValue in
                    updateSittingSetting { $0.notificationsEnabled = newValue }
                }
            }

            CompactToggle(
                title: L("sitting.settings.blur"),
                helpText: L("sitting.settings.blur.help"),
                isOn: $sittingBlurOnReminder
            )
            .onChange(of: sittingBlurOnReminder) { newValue in
                updateSittingSetting { $0.blurOnReminder = newValue }
            }
        }
    }

    private func sittingSummary(_ status: SittingDisplayState) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(L("sitting.settings.summary.current", SittingDisplayState.formatDuration(status.cycleSeconds)))
                Spacer()
                if !status.isResting {
                    Text(
                        L(
                            "sitting.settings.summary.remaining",
                            SittingDisplayState.formatDuration(status.secondsUntilReminder))
                    )
                }
            }
            if status.isResting, let remaining = status.restTargetRemainingSeconds {
                Text(
                    remaining > 0
                        ? L("sitting.restTarget.remaining", SittingDisplayState.formatDuration(ceil(remaining)))
                        : L("sitting.restTarget.complete"))
            }
        }
        .font(.system(size: 11))
    }
}
