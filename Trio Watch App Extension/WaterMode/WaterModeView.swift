import SwiftUI

/// Off: pick an interval to start. On: the countdown, snooze, interval and end.
struct WaterModeView: View {
    @Environment(\.dismiss) private var dismiss
    private let mode = WaterMode.shared

    var body: some View {
        NavigationStack {
            List {
                if mode.isActive { activeRows } else { startRows }
            }
            .navigationTitle(Text("Water Mode"))
        }
    }

    @ViewBuilder private var startRows: some View {
        Section {
            ForEach(WaterModeSchedule.intervalChoices, id: \.self) { minutes in
                Button {
                    Task { await mode.start(everyMinutes: minutes) }
                } label: {
                    HStack {
                        Image(systemName: "drop.fill").foregroundStyle(.cyan)
                        Text("Every \(minutes) min")
                        Spacer()
                        if minutes == mode.chosenMinutes { Image(systemName: "checkmark").foregroundStyle(.secondary) }
                    }
                }
            }
        } footer: {
            Text("Taps your wrist 30 seconds before a reading. Below 100 and dropping: every 5 min.")
        }
    }

    @ViewBuilder private var activeRows: some View {
        Section {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                VStack(spacing: 2) {
                    Text("\(WatchState.shared.currentGlucose) \(arrow)").font(.title2).bold()
                    status(at: context.date)
                }
                .frame(maxWidth: .infinity)
            }
            if let problem = mode.problem {
                Text(problem).font(.footnote).foregroundStyle(.orange)
            }
        }
        Section {
            if mode.snoozedUntil != nil {
                Button { mode.endSnooze() } label: { Label("End Snooze", systemImage: "bell.fill") }
            } else {
                Button { mode.snooze() } label: { Label("Snooze 30 min", systemImage: "bell.slash.fill") }
            }
            Button(role: .destructive) {
                mode.stop()
                dismiss()
            } label: { Label("End Water Mode", systemImage: "xmark.circle.fill") }
            Button { mode.lockScreen() } label: { Label("Lock Screen", systemImage: "drop.fill") }
        } footer: {
            Text("Screen locked? Hold the crown to unlock.")
        }
        Section {
            Picker("Tap Every", selection: Binding(get: { mode.chosenMinutes }, set: { mode.choose($0) })) {
                ForEach(WaterModeSchedule.intervalChoices, id: \.self) { Text("\($0) min").tag($0) }
            }
        }
    }

    private var arrow: String {
        WatchAlarms.arrow(WatchState.shared.trend.flatMap(BloodGlucose.Direction.init(rawValue:)))
    }

    @ViewBuilder private func status(at now: Date) -> some View {
        if let until = mode.snoozedUntil {
            Text("Snoozed until \(until.formatted(date: .omitted, time: .shortened))").font(.footnote)
        } else if let next = mode.nextReading {
            Text(timerInterval: now ... max(now, next), countsDown: true).font(.headline).monospacedDigit()
            Text(
                mode.effectiveMinutes < mode.chosenMinutes
                    ? "Every 5 min for now"
                    : "Every \(mode.effectiveMinutes) min"
            )
            .font(.footnote).foregroundStyle(.secondary)
        } else {
            Text("Waiting for a reading").font(.footnote)
        }
    }
}
