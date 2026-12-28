import Foundation

/// When water mode taps the wrist. Bluetooth hardly passes through water, so the taps come shortly before a sensor
/// reading is due, leaving time to lift the arm out. Pure timing: no clock, sensor or haptics of its own.
struct WaterModeSchedule: Equatable {
    struct Reading: Equatable {
        let date: Date
        let mgdl: Double
    }

    /// The sensor sends every 5 minutes.
    static let readingInterval: TimeInterval = 5 * 60
    /// How long before the reading the taps come.
    static let lead: TimeInterval = 30
    /// How long after the reading was due to look whether it came.
    static let checkAfter: TimeInterval = 75
    static let intervalChoices = [5, 10, 15, 30]
    static let snoozeMinutes = 30
    /// Below this and dropping, every reading is announced, whatever interval is chosen.
    static let watchfulBelow: Double = 100
    /// Readings of one slot are seconds apart, from the phone or the watch.
    private static let slotTolerance: TimeInterval = 60
    /// Two readings further apart than this say nothing about a drop.
    private static let longestTrendGap: TimeInterval = 35 * 60

    var chosenMinutes = 5
    /// The reading last announced by taps; the start of water mode before the first one.
    var lastAnnounced: Date
    var snoozedUntil: Date?

    /// Dropping: a falling arrow, or a newest reading lower than the one before it.
    static func isLowAndDropping(_ readings: [Reading], trendIsFalling: Bool) -> Bool {
        guard let latest = readings.last, latest.mgdl < watchfulBelow else { return false }
        if trendIsFalling { return true }
        guard readings.count >= 2 else { return false }
        let previous = readings[readings.count - 2]
        return latest.date.timeIntervalSince(previous.date) <= longestTrendGap && latest.mgdl < previous.mgdl
    }

    /// The announced reading never arrived: the arm stayed under, or the sensor skipped it.
    func missedAnnouncedReading(_ readings: [Reading], startedAt: Date, now: Date) -> Bool {
        guard lastAnnounced > startedAt, now > lastAnnounced.addingTimeInterval(Self.slotTolerance) else { return false }
        guard let latest = readings.last else { return true }
        return latest.date < lastAnnounced.addingTimeInterval(-Self.slotTolerance)
    }

    /// When to look whether the announced reading came. Nil once it is in, or once that moment has passed.
    func pendingCheck(_ readings: [Reading], startedAt: Date, now: Date) -> Date? {
        let check = lastAnnounced.addingTimeInterval(Self.checkAfter)
        guard lastAnnounced > startedAt, now < check else { return nil }
        if let latest = readings.last, latest.date >= lastAnnounced.addingTimeInterval(-Self.slotTolerance) { return nil }
        return check
    }

    func effectiveMinutes(_ readings: [Reading], trendIsFalling: Bool, startedAt: Date, now: Date) -> Int {
        if Self.isLowAndDropping(readings, trendIsFalling: trendIsFalling) { return 5 }
        if missedAnnouncedReading(readings, startedAt: startedAt, now: now) { return 5 }
        return chosenMinutes
    }

    /// The next reading to announce; its taps come `lead` earlier. Nil until a first reading gives the rhythm.
    func nextAnnouncement(_ readings: [Reading], everyMinutes: Int, now: Date) -> Date? {
        guard let anchor = readings.last?.date else { return nil }
        var earliest = max(
            now.addingTimeInterval(Self.lead),
            lastAnnounced.addingTimeInterval(TimeInterval(everyMinutes * 60) - Self.slotTolerance)
        )
        if let snoozedUntil, snoozedUntil > now {
            earliest = max(earliest, snoozedUntil.addingTimeInterval(Self.lead))
        }
        let slots = max(1, (earliest.timeIntervalSince(anchor) / Self.readingInterval).rounded(.up))
        return anchor.addingTimeInterval(slots * Self.readingInterval)
    }
}
