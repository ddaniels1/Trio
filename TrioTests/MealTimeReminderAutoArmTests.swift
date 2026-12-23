import Foundation
import Testing
@testable import Trio

@Suite("Meal-Time Reminder Auto-Arm") struct MealTimeReminderAutoArmTests {
    private func minutes(
        current: Decimal = 0,
        setByHand: Bool = false,
        enabled: Bool = true,
        carbs: Decimal = 40,
        bolus: Decimal = 3,
        external: Bool = false,
        glucose: Decimal = 120,
        presets: [Decimal] = MealTimeReminderAutoArm.defaultPresets
    ) -> Decimal {
        MealTimeReminderAutoArm.minutes(
            current: current, setByHand: setByHand, enabled: enabled, carbs: carbs,
            bolus: bolus, isExternalInsulin: external, glucose: glucose, presets: presets
        )
    }

    private func decode(_ json: String) throws -> TrioSettings {
        try JSONDecoder().decode(TrioSettings.self, from: Data(json.utf8))
    }

    @Test("A meal bolus arms 8 minutes") func mealBolus() {
        #expect(minutes() == 8)
    }

    @Test("Correction, carbs only and external insulin stay off") func notAMealBolus() {
        #expect(minutes(carbs: 0) == 0)
        #expect(minutes(bolus: 0) == 0)
        #expect(minutes(external: true) == 0)
    }

    @Test("Below 70 stays off, and a drop below 70 turns it off") func lowGlucose() {
        #expect(minutes(glucose: 69) == 0)
        #expect(minutes(current: 8, glucose: 69) == 0)
        #expect(minutes(glucose: 70) == 8)
        #expect(minutes(glucose: 0) == 8)
        #expect(minutes(current: 8, setByHand: true, glucose: 60) == 8)
    }

    @Test("Removing the carbs or bolus turns an automatic reminder off again") func disarms() {
        #expect(minutes(current: 8, carbs: 0) == 0)
        #expect(minutes(current: 8, bolus: 0) == 0)
    }

    @Test("A choice made by hand is never overridden") func handWins() {
        #expect(minutes(current: 0, setByHand: true) == 0)
        #expect(minutes(current: 20, setByHand: true) == 20)
        #expect(minutes(current: 20, setByHand: true, carbs: 0) == 20)
    }

    @Test("Option switched off never arms") func optionOff() {
        #expect(minutes(enabled: false) == 0)
    }

    @Test("The first preset sets the time") func firstPreset() {
        #expect(minutes(presets: [12, 30]) == 12)
        #expect(minutes(presets: []) == 8)
    }

    @Test("New installs start on with 8 minutes") func newInstall() {
        #expect(TrioSettings().mealTimeReminderEnabled)
        #expect(TrioSettings().mealTimeReminderPresets == [8, 15, 30])
    }

    @Test("Settings saved by regular Trio are switched on once, other settings kept") func migratesOnce() throws {
        let settings = try decode(
            #"{"mealTimeReminderEnabled": false, "mealTimeReminderPresets": [15, 30], "maxCarbs": 77, "dosingMode": "closed"}"#
        )
        #expect(settings.mealTimeReminderEnabled)
        #expect(settings.mealTimeReminderPresets == [8, 15, 30])
        #expect(settings.maxCarbs == 77)
        #expect(settings.dosingMode == .closed)
    }

    @Test("Turning it off or changing presets later is remembered") func laterChoiceSticks() throws {
        var settings = try decode("{}")
        settings.mealTimeReminderEnabled = false
        settings.mealTimeReminderPresets = [12]
        let reloaded = try decode(String(decoding: JSONEncoder().encode(settings), as: UTF8.self))
        #expect(!reloaded.mealTimeReminderEnabled)
        #expect(reloaded.mealTimeReminderPresets == [12])
    }
}
