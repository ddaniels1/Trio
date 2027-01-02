import CoreData
import Foundation
import G7SensorKit
import Swinject
import Testing

@testable import Trio

/// Trio is updated to a version that records sensors while one is already being worn.
@Suite("Sensor Record Mid-Sensor Update Tests", .serialized) struct SensorRecordUpdateTests {
    private let files = InMemoryFileStorage()
    private let storage: GlucoseStorage
    private let stack: CoreDataStack
    /// Whole seconds, as the older version saved them.
    private let start = Date(timeIntervalSince1970: (Date().timeIntervalSince1970 - 4 * 86400).rounded())

    init() async throws {
        let stack = try await CoreDataStack.createForTests()
        let context = stack.newTaskContext()
        let files = files
        let container = Container()
        let assembler = Assembler([
            StorageAssembly(), ServiceAssembly(), APSAssembly(), NetworkAssembly(), UIAssembly(), SecurityAssembly(),
            TestAssembly(testContext: context)
        ], container: container)
        container.register(FileStorage.self) { _ in files }.inObjectScope(.container)
        self.stack = stack
        storage = try #require(assembler.resolver.resolve(GlucoseStorage.self))
    }

    /// What the G7 kit has saved for a sensor that was paired days before the update.
    private func running(serial: UInt64? = 12_345_678_901) -> [SensorRecord] {
        let version = serial.map { number in
            Data([0x4A, 0x00, 0x2C, 0xC0, 0x69, 0x48, 0x9C, 0x37, 0, 0, 0x31, 0x47, 0x41, 0x41])
                + Data((0 ..< 6).map { UInt8(truncatingIfNeeded: number >> (8 * $0)) })
        }
        var state = G7CGMManagerState(rawValue: version.map { ["transmitterVersion": $0] } ?? [:])
        state.sensorID = "DXCM12"
        state.activatedAt = start
        state.pairedAt = start
        return SensorRecord.seen(in: state)
    }

    private func alreadyUploadedStart() {
        let change = NightscoutTreatment(
            eventType: .nsSensorChange, createdAt: start, enteredBy: NightscoutTreatment.local, notes: "DXCM12",
            targetTop: nil, targetBottom: nil
        )
        files.save([change], as: OpenAPS.Monitor.cgmState)
        files.save([change], as: OpenAPS.Nightscout.uploadedCGMState)
    }

    @Test("The running sensor is recorded as in use, and its uploaded start is sent again with the details")
    func runningSensor() async throws {
        alreadyUploadedStart()
        #expect(try await storage.getCGMStateNotYetUploadedToNightscout().isEmpty)

        storage.recordSensors(running())

        let log = try #require(files.retrieve(OpenAPS.Monitor.sensorRecords, as: [SensorRecord].self))
        #expect(log.map(\.serial) == ["012345678901"])
        #expect(log[0].end == nil && log[0].failedAt == nil)

        let sent = try await storage.getCGMStateNotYetUploadedToNightscout()
        #expect(sent.count == 1)
        #expect(sent.first?.createdAt == start)
        #expect(sent.first?.sensor?.serial == "012345678901")
        #expect(sent.first?.sensor?.end == nil)

        // Once it's uploaded, it isn't sent again.
        files.save(sent, as: OpenAPS.Nightscout.uploadedCGMState)
        #expect(try await storage.getCGMStateNotYetUploadedToNightscout().isEmpty)
    }

    @Test("A serial number the older version never asked for is sent when it arrives") func serialArrivesAfterUpdate() async throws {
        alreadyUploadedStart()
        storage.recordSensors(running(serial: nil))
        let first = try await storage.getCGMStateNotYetUploadedToNightscout()
        #expect(first.count == 1 && first[0].sensor != nil && first[0].sensor?.serial == nil)
        files.save(first, as: OpenAPS.Nightscout.uploadedCGMState)

        storage.recordSensors(running())
        let second = try await storage.getCGMStateNotYetUploadedToNightscout()
        #expect(second.map { $0.sensor?.serial } == ["012345678901"])
    }

    @Test("Without the older version's start entry, the next reading sends it") func noStartEntry() async throws {
        storage.recordSensors(running())
        #expect(try await storage.getCGMStateNotYetUploadedToNightscout().isEmpty)

        try await storage.storeGlucose([BloodGlucose(
            direction: .flat, date: Decimal(Date().timeIntervalSince1970 * 1000), dateString: Date(), glucose: 120,
            sessionStartDate: start, transmitterID: "DXCM12"
        )])
        let sent = try await storage.getCGMStateNotYetUploadedToNightscout()
        #expect(sent.map { $0.sensor?.serial } == ["012345678901"])
    }
}
