import Foundation
import Testing
@testable import Trio

@Suite("Water mode: when the wrist taps come") struct WaterModeScheduleTests {
    private let start = Date(timeIntervalSince1970: 1_700_000_000)

    private func at(_ minutes: Double) -> Date { start.addingTimeInterval(minutes * 60) }
    private func reading(_ minutes: Double, _ mgdl: Double) -> WaterModeSchedule.Reading { .init(date: at(minutes), mgdl: mgdl) }
    private func schedule(_ minutes: Int, announced: Double = 0, snoozed: Double? = nil) -> WaterModeSchedule {
        WaterModeSchedule(chosenMinutes: minutes, lastAnnounced: at(announced), snoozedUntil: snoozed.map(at))
    }

    private func effective(
        _ schedule: WaterModeSchedule, _ readings: [WaterModeSchedule.Reading], falling: Bool = false, now: Double
    ) -> Int {
        schedule.effectiveMinutes(readings, trendIsFalling: falling, startedAt: start, now: at(now))
    }

    @Test("Announces the reading 5 minutes after the last one") func everyReading() {
        #expect(schedule(5, announced: -10).nextAnnouncement([reading(0, 120)], everyMinutes: 5, now: at(1)) == at(5))
    }

    @Test("With under 30 s left, waits for the following reading") func tooLateForThisOne() {
        #expect(schedule(5, announced: -10).nextAnnouncement([reading(0, 120)], everyMinutes: 5, now: at(4.6)) == at(10))
    }

    @Test("Longer intervals skip readings", arguments: [10, 15, 30]) func longer(minutes: Int) {
        let next = schedule(minutes, announced: 5).nextAnnouncement([reading(5, 120)], everyMinutes: minutes, now: at(6))
        #expect(next == at(5 + Double(minutes)))
    }

    @Test("Keeps the sensor's rhythm over missed readings") func missedReadings() {
        #expect(schedule(5, announced: 15).nextAnnouncement([reading(0, 120)], everyMinutes: 5, now: at(16)) == at(20))
    }

    @Test("Seconds of drift do not skip a reading") func drift() {
        let next = schedule(10, announced: 10).nextAnnouncement([reading(9.9, 120)], everyMinutes: 10, now: at(11))
        #expect(next.map { abs($0.timeIntervalSince(at(19.9))) < 0.01 } == true)
    }

    @Test("No taps before a first reading") func noReading() {
        #expect(schedule(5).nextAnnouncement([], everyMinutes: 5, now: at(1)) == nil)
    }

    @Test("Below 100 and dropping: every 5 minutes") func lowAndDropping() {
        #expect(effective(schedule(30), [reading(0, 104), reading(5, 99)], now: 5) == 5)
        #expect(effective(schedule(30), [reading(5, 99)], falling: true, now: 5) == 5)
    }

    @Test("At 100, or below it but not dropping: the chosen interval") func notLowOrNotDropping() {
        #expect(effective(schedule(30), [reading(0, 110), reading(5, 100)], falling: true, now: 5) == 30)
        #expect(effective(schedule(30), [reading(0, 90), reading(5, 95)], now: 5) == 30)
        #expect(effective(schedule(30), [reading(0, 95), reading(5, 95)], now: 5) == 30)
    }

    @Test("Back to the chosen interval once glucose recovers") func recovers() {
        #expect(effective(schedule(15), [reading(5, 92), reading(10, 101)], now: 10) == 15)
    }

    @Test("An announced reading that never came brings every 5 minutes") func missedAnnounced() {
        #expect(effective(schedule(30, announced: 35), [reading(5, 140)], now: 36.5) == 5)
        #expect(effective(schedule(30, announced: 35), [reading(30, 140), reading(35, 141)], now: 36.5) == 30)
        #expect(effective(schedule(30, announced: 35), [reading(5, 140)], now: 34.8) == 30)
    }

    @Test("Looks for the announced reading 75 s after it was due, until it is in") func pendingCheck() {
        let announced = schedule(30, announced: 35)
        func check(_ readings: [WaterModeSchedule.Reading], now: Double) -> Date? {
            announced.pendingCheck(readings, startedAt: start, now: at(now))
        }
        #expect(check([reading(5, 140)], now: 34.6) == at(36.25))
        #expect(check([reading(5, 140)], now: 36) == at(36.25))
        #expect(check([reading(5, 140)], now: 36.25) == nil)
        #expect(check([reading(35.1, 140)], now: 35.5) == nil)
        #expect(schedule(30).pendingCheck([reading(-5, 140)], startedAt: start, now: at(0.5)) == nil)
    }

    @Test("A snooze holds the taps, the low rule included") func snooze() {
        let snoozed = schedule(5, snoozed: 32)
        let next = snoozed.nextAnnouncement([reading(0, 120)], everyMinutes: 5, now: at(2))
        #expect(next == at(35))
        #expect(snoozed.nextAnnouncement([reading(30, 120)], everyMinutes: 5, now: at(33)) == at(35))
    }
}
