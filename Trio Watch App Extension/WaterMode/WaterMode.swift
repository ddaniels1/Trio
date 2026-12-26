import Foundation
import HealthKit
import Observation
import WatchKit

/// Taps the wrist 30 s before a sensor reading is due, so the arm can come out of the water for it. A swimming
/// workout session keeps the app running with the screen off and allows Water Lock; no workout is saved to Health.
/// Trio's own glucose alarms are untouched, by the snooze too.
@MainActor @Observable final class WaterMode: NSObject {
    static let shared = WaterMode()

    private enum Key {
        static let minutes = "waterModeMinutes"
        static let startedAt = "waterModeStartedAt"
    }

    private(set) var isActive = false
    /// Taps can't be relied on with the screen off.
    private(set) var problem: String?
    private(set) var nextReading: Date?
    private(set) var effectiveMinutes = 5
    private(set) var schedule: WaterModeSchedule
    private var startedAt = Date.distantPast

    @ObservationIgnored private let store = HKHealthStore()
    @ObservationIgnored private var session: HKWorkoutSession?
    @ObservationIgnored private var timer: Task<Void, Never>?

    var chosenMinutes: Int { schedule.chosenMinutes }
    var snoozedUntil: Date? { schedule.snoozedUntil.flatMap { $0 > Date() ? $0 : nil } }

    override private init() {
        let saved = UserDefaults.standard.integer(forKey: Key.minutes)
        schedule = WaterModeSchedule(
            chosenMinutes: WaterModeSchedule.intervalChoices.contains(saved) ? saved : 5,
            lastAnnounced: .distantPast
        )
        super.init()
    }

    // MARK: - On and off

    func start(everyMinutes minutes: Int) async {
        guard !isActive else { return choose(minutes) }
        activate(at: Date())
        choose(minutes)
        do {
            let workout = HKObjectType.workoutType()
            try await store.requestAuthorization(toShare: [workout], read: [])
            // the answer can take a moment to show in the status
            for _ in 0 ..< 10 where store.authorizationStatus(for: workout) != .sharingAuthorized {
                try await Task.sleep(for: .milliseconds(300))
            }
            // ended while the permission was asked for
            guard isActive else { return }
            guard store.authorizationStatus(for: workout) == .sharingAuthorized else {
                return report(String(localized: "Allow Workouts for Trio in Health, or taps stop when the screen is off."))
            }
            let configuration = HKWorkoutConfiguration()
            configuration.activityType = .swimming
            configuration.swimmingLocationType = .openWater
            configuration.locationType = .outdoor
            let session = try HKWorkoutSession(healthStore: store, configuration: configuration)
            session.delegate = self
            self.session = session
            session.startActivity(with: Date())
        } catch {
            guard isActive else { return }
            WatchLogger.shared.warning(.lifecycle, "Water mode: no workout session", error: error)
            report(String(localized: "Taps stop when the screen is off."))
        }
    }

    func stop() {
        isActive = false
        problem = nil
        nextReading = nil
        schedule.snoozedUntil = nil
        timer?.cancel()
        timer = nil
        UserDefaults.standard.removeObject(forKey: Key.startedAt)
        let ending = session
        session = nil
        ending?.end()
        WatchLogger.shared.info(.lifecycle, "Water mode off")
    }

    /// After a crash watchOS relaunches the app to take its session back.
    func recover() {
        store.recoverActiveWorkoutSession { session, _ in
            Task { @MainActor in
                guard let session else { return }
                guard let started = UserDefaults.standard.object(forKey: Key.startedAt) as? Date else { return session.end() }
                session.delegate = self
                self.session = session
                self.activate(at: started)
                self.schedule.lastAnnounced = Date()
                self.reschedule()
            }
        }
    }

    private func activate(at date: Date) {
        isActive = true
        problem = nil
        startedAt = date
        schedule.lastAnnounced = date
        schedule.snoozedUntil = nil
        UserDefaults.standard.set(date, forKey: Key.startedAt)
        WatchLogger.shared.info(.lifecycle, "Water mode on")
    }

    // MARK: - While on

    func choose(_ minutes: Int) {
        schedule.chosenMinutes = minutes
        UserDefaults.standard.set(minutes, forKey: Key.minutes)
        reschedule()
    }

    func snooze() {
        schedule.snoozedUntil = Date().addingTimeInterval(TimeInterval(WaterModeSchedule.snoozeMinutes * 60))
        reschedule()
    }

    func endSnooze() {
        schedule.snoozedUntil = nil
        reschedule()
    }

    /// Only possible while the workout session runs and Trio is in front. Hold the crown to unlock.
    func lockScreen() {
        guard session?.state == .running, WKApplication.shared().applicationState == .active else { return }
        WKInterfaceDevice.current().enableWaterLock()
    }

    /// Called with every new reading, from the phone or the watch's own sensor link.
    func readingsChanged() {
        guard isActive else { return }
        reschedule()
    }

    private func reschedule() {
        timer?.cancel()
        guard isActive else { return }
        let now = Date()
        let readings = currentReadings()
        effectiveMinutes = schedule.effectiveMinutes(
            readings,
            trendIsFalling: trendIsFalling,
            startedAt: startedAt,
            now: now
        )
        nextReading = schedule.nextAnnouncement(readings, everyMinutes: effectiveMinutes, now: now)
        guard let nextReading else { return }
        let delay = nextReading.addingTimeInterval(-WaterModeSchedule.lead).timeIntervalSince(now)
        timer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(delay, 0)), tolerance: .milliseconds(200))
            guard !Task.isCancelled else { return }
            await self?.announce(nextReading)
        }
    }

    private func announce(_ reading: Date) async {
        schedule.lastAnnounced = reading
        WatchLogger.shared.info(.lifecycle, "Water mode: tapping for the reading at \(reading)")
        await Self.playStaccato()
        guard isActive, !Task.isCancelled else { return }
        // looks again once the reading should be in: a missed one brings the taps back to every 5 minutes
        let check = reading.addingTimeInterval(75).timeIntervalSince(Date())
        try? await Task.sleep(for: .seconds(max(check, 0)))
        guard !Task.isCancelled else { return }
        reschedule()
    }

    /// Quick, even taps in three bursts: unlike the slow triple of urgent low.
    private static func playStaccato() async {
        for burst in 0 ..< 3 {
            if burst > 0 { try? await Task.sleep(for: .milliseconds(700)) }
            for _ in 0 ..< 5 {
                guard !Task.isCancelled else { return }
                WKInterfaceDevice.current().play(.start)
                try? await Task.sleep(for: .milliseconds(220))
            }
        }
    }

    private var trendIsFalling: Bool {
        switch WatchState.shared.trend.flatMap(BloodGlucose.Direction.init(rawValue:)) {
        case .doubleDown,
             .fortyFiveDown,
             .singleDown,
             .tripleDown: return true
        default: return false
        }
    }

    private func currentReadings() -> [WaterModeSchedule.Reading] {
        let state = WatchState.shared
        let toMgdl = state.glucoseRange.isMmol ? 1 / 0.0555 : 1
        return state.glucoseValues.suffix(2).map { .init(date: $0.date, mgdl: $0.glucose * toMgdl) }
    }

    private func report(_ message: String) {
        problem = message
        WKInterfaceDevice.current().play(.failure)
    }

    fileprivate func sessionEnded(_ ended: HKWorkoutSession) {
        // only one app can run a workout: another one starting ends this one
        guard isActive, ended === session else { return }
        stop()
        WatchAlarms.shared.notify(
            id: WatchAlarms.notificationPrefix + "waterMode",
            title: String(localized: "Water Mode Stopped"),
            body: String(localized: "No more taps before readings. Open Trio to turn it on again.")
        )
        WKInterfaceDevice.current().play(.failure)
    }
}

extension WaterMode: HKWorkoutSessionDelegate {
    nonisolated func workoutSession(
        _ workoutSession: HKWorkoutSession,
        didChangeTo toState: HKWorkoutSessionState,
        from _: HKWorkoutSessionState,
        date _: Date
    ) {
        Task { @MainActor in
            switch toState {
            case .running: self.lockScreen()
            case .ended,
                 .stopped: self.sessionEnded(workoutSession)
            default: break
            }
        }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
        Task { @MainActor in
            WatchLogger.shared.warning(.lifecycle, "Water mode: workout session failed", error: error)
            self.sessionEnded(workoutSession)
        }
    }
}
