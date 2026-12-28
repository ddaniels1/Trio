import Foundation
import Testing
@testable import Trio

/// The real timer, on the real clock: Trio coming to the front or a phone update must not disturb it.
@MainActor @Suite("Water mode: updates around the taps") struct WaterModeTimerTests {
    @MainActor final class Wrist {
        var taps = 0
    }

    /// On, every 30 minutes, with taps due in half a second.
    private func waterMode(_ wrist: Wrist) -> WaterMode {
        let last = Date().addingTimeInterval(WaterModeSchedule.lead + 0.5 - WaterModeSchedule.readingInterval)
        let mode = WaterMode(tap: { wrist.taps += 1 }, readings: { [.init(date: last, mgdl: 140)] })
        mode.activate(at: Date().addingTimeInterval(-60 * 60))
        mode.choose(30)
        return mode
    }

    private func waitForTaps(_ wrist: Wrist) async throws {
        for _ in 0 ..< 200 where wrist.taps < 2 { try await Task.sleep(for: .milliseconds(20)) }
        #expect(wrist.taps >= 2)
    }

    @Test("Taps finish when Trio comes to the front") func tapsFinish() async throws {
        let wrist = Wrist()
        let mode = waterMode(wrist)
        defer { mode.stop() }
        try await waitForTaps(wrist)
        mode.readingsChanged()
        try await Task.sleep(for: .seconds(7))
        #expect(wrist.taps == 15)
    }

    @Test("Ending or snoozing stops the taps", arguments: [true, false]) func tapsStop(ending: Bool) async throws {
        let wrist = Wrist()
        let mode = waterMode(wrist)
        defer { mode.stop() }
        try await waitForTaps(wrist)
        if ending { mode.stop() } else { mode.snooze() }
        let soFar = wrist.taps
        try await Task.sleep(for: .seconds(2))
        #expect(wrist.taps == soFar)
    }

    @Test("An update after the taps keeps the look for a missed reading") func keepsCheck() async throws {
        let wrist = Wrist()
        let mode = waterMode(wrist)
        defer { mode.stop() }
        try await waitForTaps(wrist)
        let announced = try #require(mode.nextReading)
        mode.readingsChanged()
        #expect(mode.wakesAt == announced.addingTimeInterval(WaterModeSchedule.checkAfter))
        #expect(mode.nextReading == announced)
    }
}
