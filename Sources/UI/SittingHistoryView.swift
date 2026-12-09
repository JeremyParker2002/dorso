import SwiftUI

struct SittingHistoryView: View {
    @State private var snapshot = SittingSnapshot()
    @State private var selectedDayKey = DailyStats.dayKey(for: Date())

    private var dayKeys: [String] {
        Array(Set(snapshot.dailyStats.keys).union([DailyStats.dayKey(for: Date())])).sorted(by: >)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(L("sitting.history.title")).font(.headline)
                Spacer()
                Picker(L("sitting.history.day"), selection: $selectedDayKey) {
                    ForEach(dayKeys, id: \.self) { key in Text(key).tag(key) }
                }
                .frame(width: 175)
                Button(L("sitting.history.refresh"), action: reload)
            }

            if let day = snapshot.dailyStats[selectedDayKey] {
                let sessions = SittingHistoryPresentation.workSessions(day)
                let away = SittingHistoryPresentation.awayEpisodes(day)
                let breaks = SittingHistoryPresentation.breaks(day)
                HStack(spacing: 8) {
                    metric(L("sitting.history.present"), value: SittingDisplayState.formatDuration(day.presentSeconds))
                    metric(
                        L("sitting.history.away"), value: L("sitting.history.countDuration", away.count, duration(away))
                    )
                    metric(
                        L("sitting.history.rest"),
                        value: L("sitting.history.countDuration", breaks.count, duration(breaks)))
                }
                Text(L("sitting.history.eventSummary", day.postureEventCount, day.blurEventCount))
                    .font(.subheadline)
                Text(L("sitting.history.eventHelp"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                let unsegmented = day.presentSeconds - day.presentPeriods.reduce(0) { $0 + $1.seconds }
                if unsegmented > 1 {
                    Text(L("sitting.history.unsegmented", SittingDisplayState.formatDuration(unsegmented)))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if day.presentPeriods.isEmpty && day.awayPeriods.isEmpty && day.restPeriods.isEmpty {
                    Text(L("sitting.history.noDetail")).foregroundStyle(.secondary)
                } else {
                    Text(L("sitting.history.sessions", sessions.count))
                        .font(.subheadline.weight(.semibold))
                    ForEach(sessions.indices, id: \.self) { index in
                        sessionCard(sessions[index], away: away)
                    }
                    if !away.isEmpty {
                        DisclosureGroup(L("sitting.history.awayDetail")) {
                            ForEach(away.indices, id: \.self) { index in periodRow(away[index]) }
                        }
                    }
                    if !breaks.isEmpty {
                        DisclosureGroup(L("sitting.history.restDetail")) {
                            ForEach(breaks.indices, id: \.self) { index in periodRow(breaks[index]) }
                        }
                    }
                    Text(L("sitting.history.note"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else {
                Text(L("sitting.history.empty")).foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(NSColor.controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
        .onAppear(perform: reload)
    }

    private func metric(_ title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.subheadline.weight(.semibold))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color(NSColor.windowBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
    }

    private func sessionCard(_ session: SittingPeriod, away: [SittingPeriod]) -> some View {
        let trips = away.filter { $0.startedAt >= session.startedAt && $0.endedAt <= session.endedAt }
        return VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(timeRange(session)).font(.subheadline.weight(.semibold))
                Spacer()
                Text(L("sitting.history.effective", SittingDisplayState.formatDuration(session.seconds)))
                    .font(.subheadline)
            }
            HStack(spacing: 14) {
                if !trips.isEmpty { Text(L("sitting.history.tripSummary", trips.count, duration(trips))) }
                if session.postureEventCount > 0 || session.blurEventCount > 0 {
                    Text(L("sitting.history.events", session.postureEventCount, session.blurEventCount))
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(NSColor.windowBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
    }

    private func periodRow(_ period: SittingPeriod) -> some View {
        HStack {
            Text(timeRange(period))
            Spacer()
            Text(SittingDisplayState.formatDuration(period.seconds))
        }
        .font(.caption)
        .padding(.vertical, 2)
    }

    private func timeRange(_ period: SittingPeriod) -> String {
        "\(period.startedAt.formatted(date: .omitted, time: .shortened))–\(period.endedAt.formatted(date: .omitted, time: .shortened))"
    }

    private func duration(_ periods: [SittingPeriod]) -> String {
        SittingDisplayState.formatDuration(periods.reduce(0) { $0 + $1.seconds })
    }

    private func reload() {
        if let loaded = try? SittingStore().load() { snapshot = loaded }
        if !dayKeys.contains(selectedDayKey) { selectedDayKey = dayKeys.first ?? selectedDayKey }
    }
}
