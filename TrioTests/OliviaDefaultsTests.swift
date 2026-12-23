import Foundation
import Testing
@testable import Trio

@Suite("Olivia 1.0 defaults") struct OliviaDefaultsTests {
    private func decode(_ json: String) throws -> TrioSettings {
        try JSONDecoder().decode(TrioSettings.self, from: Data(json.utf8))
    }

    @Test("New installs start on with 8 minutes") func newInstall() {
        #expect(TrioSettings().mealTimeReminderEnabled)
        #expect(TrioSettings().useLiveActivity)
        #expect(TrioSettings().mealTimeReminderPresets == [8, 15, 30])
    }

    @Test("Settings saved by regular Trio are switched on once, other settings kept") func migratesOnce() throws {
        let settings = try decode(
            #"{"mealTimeReminderEnabled": false, "mealTimeReminderPresets": [15, 30], "useLiveActivity": false, "maxCarbs": 77, "dosingMode": "closed"}"#
        )
        #expect(settings.mealTimeReminderEnabled)
        #expect(settings.useLiveActivity)
        #expect(settings.mealTimeReminderPresets == [8, 15, 30])
        #expect(settings.maxCarbs == 77)
        #expect(settings.dosingMode == .closed)
    }

    @Test("Turning it off or changing presets later is remembered") func laterChoiceSticks() throws {
        var settings = try decode("{}")
        settings.mealTimeReminderEnabled = false
        settings.useLiveActivity = false
        settings.mealTimeReminderPresets = [12]
        let reloaded = try decode(String(decoding: JSONEncoder().encode(settings), as: UTF8.self))
        #expect(!reloaded.mealTimeReminderEnabled)
        #expect(!reloaded.useLiveActivity)
        #expect(reloaded.mealTimeReminderPresets == [12])
    }
}
