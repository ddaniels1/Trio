import Foundation

/// Olivia 1.0: decides when "Remind Me to Eat" is ticked automatically.
///
/// Only a meal bolus from the pump arms it: a correction bolus has no meal to wait for, carbs
/// without a bolus may be treating a low, and external insulin is often logged after the fact.
/// It also stays off while glucose is below `minimumGlucose`, when eating should not wait.
enum MealTimeReminderAutoArm {
    static let defaultMinutes: Decimal = 8
    /// mg/dL
    static let minimumGlucose: Decimal = 70
    static let defaultPresets: [Decimal] = [defaultMinutes, 15, 30]

    /// The lead time to use, where 0 means "off". A choice made by hand always wins.
    /// `glucose` is in mg/dL, where 0 means there is no reading.
    static func minutes(
        current: Decimal,
        setByHand: Bool,
        enabled: Bool,
        carbs: Decimal,
        bolus: Decimal,
        isExternalInsulin: Bool,
        glucose: Decimal,
        presets: [Decimal]
    ) -> Decimal {
        guard enabled, !setByHand else { return current }
        guard carbs > 0, bolus > 0, !isExternalInsulin else { return 0 }
        guard glucose <= 0 || glucose >= minimumGlucose else { return 0 }
        return presets.first ?? defaultMinutes
    }
}
