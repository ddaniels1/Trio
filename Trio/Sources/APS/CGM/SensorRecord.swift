import Foundation
import G6SensorCore
import G6SensorKit
import G7SensorKit
import LoopKit

/// One Dexcom sensor: which one it was, when it was inserted and how it ended. Trio keeps a record of
/// every sensor so that the Sensor Swap app can report the one that failed, not the one that replaced it.
struct SensorRecord: JSON, Equatable {
    /// Dexcom's own product name, never translated: Sensor Swap matches on it.
    var product: String
    /// The advertised name of a G7 (DXCMxx), or the transmitter ID of a G6. Names repeat between sensors.
    var name: String
    /// The number printed on the applicator. For a G6, the transmitter's.
    var serial: String?
    var lifeInDays: Int?
    var pairedAt: Date?
    /// When the sensor was inserted, by its own clock.
    var start: Date?
    var failedAt: Date?
    var failure: String?
    /// Nil while the sensor is in use.
    var end: Date?
    var endReason: String?
}

extension SensorRecord {
    private static let maxRecords = 100
    private static let sameSession: TimeInterval = 60 * 60
    private static let g6Name = "Dexcom G6"

    /// The sensors a CGM knows about, oldest first. Nil when the CGM isn't a Dexcom one.
    static func seen(by manager: CGMManager) -> [SensorRecord]? {
        switch manager {
        case let manager as G7CGMManager: return seen(in: manager.state)
        case let manager as G6SensorKit.G6CGMManager: return seen(in: manager.state)
        default: return nil
        }
    }

    static func seen(in state: G7CGMManagerState) -> [SensorRecord] {
        var records: [SensorRecord] = []
        if let previous = state.previousSensor {
            records.append(SensorRecord(
                product: g7Name(previous.sensorID, sessionLength: previous.sessionLength),
                name: previous.sensorID,
                serial: previous.serialNumber.map(printed),
                lifeInDays: days(previous.sessionLength),
                pairedAt: previous.pairedAt,
                start: previous.activatedAt,
                failedAt: previous.failedAt,
                failure: previous.failureMessage,
                end: previous.endedAt,
                endReason: previous.endReason.rawValue
            ))
        }
        // An emulated sensor is nothing Dexcom could replace.
        if let sensorID = state.sensorID, state.sensorAuthenticity != .simulated {
            let sessionLength = state.extendedVersion?.sessionLength
            records.append(SensorRecord(
                product: g7Name(sensorID, sessionLength: sessionLength),
                name: sensorID,
                serial: (state.transmitterVersion?.serialNumberString).map(printed),
                lifeInDays: days(sessionLength),
                pairedAt: state.pairedAt,
                start: state.activatedAt,
                failedAt: state.sensorFailedAt,
                failure: state.sensorFailureMessage
            ))
        }
        // Warming up beside the current sensor. Its serial number is read once it takes over.
        if let next = state.nextSensor, next.authenticity != .simulated {
            records.append(SensorRecord(
                product: g7Name(next.sensorID, sessionLength: nil),
                name: next.sensorID,
                pairedAt: next.pairedAt,
                start: next.activatedAt,
                failedAt: next.failedAt
            ))
        }
        return records
    }

    static func seen(in state: G6CGMManagerState) -> [SensorRecord] {
        guard let start = state.sensorStartDate else { return [] }
        let failed = state.latestReading.flatMap { $0.date > start && $0.calibrationState.isSensorFailed ? $0 : nil }
        return [SensorRecord(
            product: g6Name,
            name: state.transmitterID,
            serial: state.transmitterID,
            lifeInDays: state.sensorLifeDays,
            start: start,
            failedAt: failed?.date,
            failure: failed.map { String(describing: $0.calibrationState) }
        )]
    }

    /// The record of every sensor so far, brought up to date with the ones the CGM knows about now.
    static func merge(_ seen: [SensorRecord], into log: [SensorRecord], now: Date = Date()) -> [SensorRecord] {
        var log = log
        var matched = Set<Int>()
        for sensor in seen {
            let index = log.firstIndex { $0.isSameSensor(as: sensor) }
            var record = index.map { log[$0] } ?? sensor
            // A number another sensor already has was left over from that one, so it is not this sensor's.
            let isTaken = sensor.product != g6Name && log.indices.contains {
                $0 != index && log[$0].serial != nil && log[$0].serial == sensor.serial
            }
            record.serial = isTaken ? (index == nil ? nil : record.serial) : sensor.serial ?? record.serial
            if let life = sensor.lifeInDays {
                record.lifeInDays = life
                record.product = sensor.product
            }
            // The first start stands: the one worked out from later readings wobbles by seconds.
            record.start = record.start ?? sensor.start
            record.pairedAt = record.pairedAt ?? sensor.pairedAt
            record.failedAt = record.failedAt ?? sensor.failedAt
            record.failure = record.failure ?? sensor.failure
            // Back in use clears the end. Otherwise the first one stands, as saving a date rounds it.
            record.end = sensor.end.map { record.end ?? $0 }
            record.endReason = sensor.endReason
            if let index {
                log[index] = record
                matched.insert(index)
            } else {
                log.append(record)
                matched.insert(log.count - 1)
            }
        }
        // In use when last seen and now unknown to the CGM: it was taken off.
        for index in log.indices where log[index].end == nil && !matched.contains(index) {
            log[index].end = log[index].failedAt ?? now
            log[index].endReason = "removed"
        }
        return Array(log.sorted { $0.sortDate < $1.sortDate }.suffix(maxRecords))
    }

    /// Adds the sensor details to the sensor changes Trio uploads, which is how Sensor Swap gets them on
    /// another phone. A sensor that ended without a single reading has no sensor change yet, so it gets one.
    static func attach(
        _ records: [SensorRecord],
        to changes: [NightscoutTreatment],
        now: Date = Date()
    ) -> [NightscoutTreatment] {
        let sameChange: TimeInterval = 5 * 60
        var changes = changes
        for record in records {
            guard let start = record.start, now.timeIntervalSince(start) < 30 * 24 * 60 * 60 else { continue }
            let index = changes.firstIndex { change in
                change.createdAt.map { abs($0.timeIntervalSince(start)) < sameChange } ?? false
            }
            if let index {
                changes[index].sensor = record
            } else if record.end != nil || record.failedAt != nil {
                changes.append(NightscoutTreatment(
                    eventType: .nsSensorChange,
                    createdAt: start,
                    enteredBy: NightscoutTreatment.local,
                    notes: record.name,
                    targetTop: nil,
                    targetBottom: nil,
                    sensor: record
                ))
            }
        }
        return changes
    }

    private func isSameSensor(as other: SensorRecord) -> Bool {
        guard name == other.name else { return false }
        if let start, let otherStart = other.start {
            return abs(start.timeIntervalSince(otherStart)) < Self.sameSession
        }
        // Until a sensor's first reading, only the time it was paired is known.
        guard let pairedAt, let otherPairedAt = other.pairedAt else { return false }
        return abs(pairedAt.timeIntervalSince(otherPairedAt)) < Self.sameSession
    }

    private var sortDate: Date { start ?? pairedAt ?? .distantPast }

    /// The sensor sends its serial number as a number, which drops the zeros it is printed with.
    private static func printed(_ serial: String) -> String {
        String(repeating: "0", count: max(0, 12 - serial.count)) + serial
    }

    private static func days(_ sessionLength: TimeInterval?) -> Int? {
        sessionLength.map { Int((($0 - G7Sensor.gracePeriod) / (24 * 60 * 60)).rounded()) }
    }

    private static func g7Name(_ sensorID: String, sessionLength: TimeInterval?) -> String {
        switch G7SensorModel(advertisedName: sensorID) {
        case .onePlus: return "Dexcom ONE+"
        case .stelo: return "Dexcom Stelo"
        case .g7,
             nil: return days(sessionLength) == 15 ? "Dexcom G7 15 Day" : "Dexcom G7"
        }
    }
}

/// The copy of the record that Sensor Swap reads on the same phone, in the folder the two apps share.
enum SharedSensorRecords {
    static let fileName = "sensor-records.json"

    static func save(_ records: [SensorRecord]) {
        guard let group = Bundle.main.appGroupSuiteName,
              let folder = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
        else {
            warning(.cgm, "Sensor record not shared: no app group folder")
            return
        }
        do {
            // Sensors change while the phone is locked.
            try JSONCoding.encoder.encode(records).write(
                to: folder.appendingPathComponent(fileName),
                options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
            )
        } catch {
            warning(.cgm, "Sharing the sensor record failed", error: error)
        }
    }
}

extension Foundation.Notification.Name {
    /// The record of sensors changed and should reach Nightscout without waiting for a reading.
    static let sensorRecordsDidChange = Foundation.Notification.Name("sensorRecordsDidChange")
}
