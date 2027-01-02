import Foundation
import G6SensorKit
import G7SensorKit
import Swinject
import Testing

@testable import Trio

@Suite("Sensor Record Tests") struct SensorRecordTests {
    private let now = Date(timeIntervalSince1970: 1_798_700_000)
    private func ago(_ days: Double) -> Date { now.addingTimeInterval(-days * 86400) }

    /// What a G7 answers when asked for its version, with the serial number in the last six bytes.
    private func version(serial: UInt64) -> Data {
        Data([0x4A, 0x00, 0x2C, 0xC0, 0x69, 0x48, 0x9C, 0x37, 0, 0, 0x31, 0x47, 0x41, 0x41])
            + Data((0 ..< 6).map { UInt8(truncatingIfNeeded: serial >> (8 * $0)) })
    }

    private func g7(
        _ name: String?,
        start: Date? = nil,
        serial: UInt64? = nil,
        failedAt: Date? = nil,
        previous: G7SensorRecord? = nil
    ) -> G7CGMManagerState {
        var state = G7CGMManagerState(rawValue: serial.map { ["transmitterVersion": version(serial: $0)] } ?? [:])
        state.sensorID = name
        state.activatedAt = start
        state.pairedAt = start
        state.sensorFailedAt = failedAt
        state.sensorFailureMessage = failedAt.map { _ in "sensorFailed" }
        state.previousSensor = previous
        return state
    }

    private func ended(
        _ name: String,
        start: Date,
        end: Date,
        serial: String?,
        reason: G7SensorRecord.EndReason = .failed
    ) -> G7SensorRecord {
        G7SensorRecord(
            sensorID: name, pairingCode: "1234", serialNumber: serial, firmwareVersion: nil, pairedAt: start,
            activatedAt: start, sessionLength: 10.5 * 86400, warmupDuration: nil, endedAt: end, endReason: reason,
            failureMessage: reason == .failed ? "sensorFailed" : nil, failedAt: reason == .failed ? end : nil
        )
    }

    /// Through the file and back, as happens between any two updates.
    private func saved(_ log: [SensorRecord]) throws -> [SensorRecord] {
        try JSONCoding.decoder.decode([SensorRecord].self, from: JSONCoding.encoder.encode(log))
    }

    @Test("The serial number joins the record when the sensor sends it, zeros included") func serialArrivesLater() {
        var log = SensorRecord.merge(SensorRecord.seen(in: g7("DXCM12", start: ago(1))), into: [], now: now)
        #expect(log.count == 1 && log[0].serial == nil && log[0].start == ago(1))

        log = SensorRecord.merge(
            SensorRecord.seen(in: g7("DXCM12", start: ago(1).addingTimeInterval(4), serial: 12_345_678_901)), into: log, now: now
        )
        #expect(log.count == 1)
        #expect(log[0].serial == "012345678901")
        #expect(log[0].start == ago(1))
        #expect(log[0].end == nil)
    }

    @Test("A failed sensor keeps its own serial number after the next one goes on") func failedThenReplaced() throws {
        var log = SensorRecord.merge(SensorRecord.seen(in: g7("DXCM12", start: ago(4), serial: 111_111_111_111)), into: [], now: now)
        log = SensorRecord.merge(
            SensorRecord.seen(in: g7("DXCM12", start: ago(4), serial: 111_111_111_111, failedAt: ago(1))), into: log, now: now
        )
        #expect(log[0].failedAt == ago(1) && log[0].end == nil)

        let previous = ended("DXCM12", start: ago(4), end: ago(1), serial: "111111111111")
        log = SensorRecord.merge(
            SensorRecord.seen(in: g7("DXCM34", start: ago(0.9), serial: 222_222_222_222, previous: previous)), into: log, now: now
        )
        #expect(log.map(\.serial) == ["111111111111", "222222222222"])
        #expect(log.map(\.endReason) == ["failed", nil])
        #expect(log[0].end == ago(1) && log[1].end == nil)
        #expect(log[0].lifeInDays == 10 && log[0].product == "Dexcom G7")
    }

    @Test("A number left over from the last sensor is never given to the next") func leftoverSerial() {
        let previous = ended("DXCM12", start: ago(4), end: ago(1), serial: "111111111111")
        let state = g7("DXCM34", start: ago(0.9), serial: 111_111_111_111, previous: previous)
        let log = SensorRecord.merge(SensorRecord.seen(in: state), into: [], now: now)
        #expect(log.map(\.serial) == ["111111111111", nil])
    }

    @Test("Two sensors that share a name are kept apart") func repeatedName() {
        let previous = ended("DXCM12", start: ago(11), end: ago(1), serial: "111111111111", reason: .sessionEnded)
        let state = g7("DXCM12", start: ago(0.9), serial: 222_222_222_222, previous: previous)
        let log = SensorRecord.merge(SensorRecord.seen(in: state), into: [], now: now)
        #expect(log.map(\.serial) == ["111111111111", "222222222222"])
    }

    @Test("Seeing the same sensors again changes nothing, so nothing is sent again") func stable() throws {
        let odd = 0.123456789
        let previous = ended("DXCM12", start: ago(4 + odd), end: ago(1 + odd), serial: "111111111111")
        let state = g7("DXCM34", start: ago(odd), serial: 222_222_222_222, previous: previous)
        let log = try saved(SensorRecord.merge(SensorRecord.seen(in: state), into: [], now: now))
        #expect(SensorRecord.merge(SensorRecord.seen(in: state), into: log, now: now.addingTimeInterval(300)) == log)
    }

    @Test("A sensor the CGM no longer knows is closed, and reopened if it comes back") func removedAndBack() {
        let state = g7("DXCM12", start: ago(2), serial: 111_111_111_111)
        var log = SensorRecord.merge(SensorRecord.seen(in: state), into: [], now: ago(1))
        log = SensorRecord.merge(SensorRecord.seen(in: g7(nil)), into: log, now: now)
        #expect(log[0].end == now && log[0].endReason == "removed")
        log = SensorRecord.merge(SensorRecord.seen(in: state), into: log, now: now)
        #expect(log.count == 1 && log[0].end == nil && log[0].endReason == nil)
    }

    @Test("A simulated sensor is left out") func simulated() {
        var state = g7("DXCM12", start: ago(1), serial: 111_111_111_111)
        state.sensorAuthenticity = .simulated
        #expect(SensorRecord.seen(in: state).isEmpty)
    }

    @Test("One G6 transmitter runs several sensors, all with its serial number") func g6() {
        var state = G6CGMManagerState(
            transmitterID: "8GSYN1", passiveModeEnabled: false, transmitterSlot: .default,
            transmitterExpiryInDays: 90, isOnboarded: true
        )
        state.sensorStartDate = ago(12)
        var log = SensorRecord.merge(SensorRecord.seen(in: state), into: [], now: ago(11))
        state.sensorStartDate = ago(1)
        log = SensorRecord.merge(SensorRecord.seen(in: state), into: log, now: ago(1))
        #expect(log.map(\.serial) == ["8GSYN1", "8GSYN1"])
        #expect(log.map(\.start) == [ago(12), ago(1)])
        #expect(log[0].end == ago(1) && log[1].end == nil)
    }

    @Test("Details go on the matching sensor change, and the pairing code goes nowhere") func nightscout() throws {
        let previous = ended("DXCM12", start: ago(4), end: ago(1), serial: "111111111111")
        let state = g7("DXCM34", start: ago(0.9), serial: 222_222_222_222, previous: previous)
        let log = SensorRecord.merge(SensorRecord.seen(in: state), into: [], now: now)
        let change = NightscoutTreatment(
            eventType: .nsSensorChange, createdAt: ago(0.9).addingTimeInterval(20), notes: "DXCM34", targetTop: nil, targetBottom: nil
        )
        let sent = SensorRecord.attach(log, to: [change], now: now)
        #expect(sent.count == 2)
        #expect(sent[0].createdAt == change.createdAt && sent[0].sensor?.serial == "222222222222")
        #expect(sent[1].createdAt == ago(4) && sent[1].sensor?.failedAt == ago(1))

        let text = try #require(String(data: JSONCoding.encoder.encode(sent), encoding: .utf8))
        #expect(text.contains("\"serial\" : \"111111111111\""))
        #expect(!text.contains("1234\"") && !text.localizedCaseInsensitiveContains("pairingCode"))
    }

    @Test("A running sensor gets no sensor change of its own, and old ones aren't sent again") func nothingExtra() {
        let running = SensorRecord(product: "Dexcom G7", name: "DXCM12", start: ago(1))
        let old = SensorRecord(product: "Dexcom G7", name: "DXCM34", start: ago(40), end: ago(31))
        #expect(SensorRecord.attach([old, running], to: [], now: now).isEmpty)
    }
}
