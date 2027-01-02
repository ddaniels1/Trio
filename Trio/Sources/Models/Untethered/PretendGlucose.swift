import Foundation

/// Pretend glucose for trying watch mode with a real pod and no sensor. Only the pod-only test app
/// (PodOnlyTest.xcconfig) is built with POD_ONLY_TEST; every other build refuses it on the phone and on the watch.
/// The values are made up and don't react to insulin: nobody may wear a pod dosed on them.
enum PretendCGM {
    /// What the grant carries in place of a CGM kit's `pluginIdentifier`.
    static let managerIdentifier = "PretendCGM"

    static let isAllowed: Bool = {
        #if POD_ONLY_TEST
            return true
        #else
            return false
        #endif
    }()

    /// The state the watch builds its pretend sensor from, or nil: another glucose source, or not the test app.
    static func handOverState(
        isSimulator: Bool,
        allowed: Bool = isAllowed,
        defaults: UserDefaults = .standard
    ) -> [String: Any]? {
        guard allowed, isSimulator else { return nil }
        return PretendGlucoseCurve(defaults: defaults).state
    }
}

/// The curve of the phone's Glucose Simulator without its noise. It follows the clock, so the watch goes on where the
/// phone's readings stopped.
struct PretendGlucoseCurve: Equatable {
    static let interval: TimeInterval = 5 * 60

    let center: Double
    let amplitude: Double
    let period: Double

    init(center: Double = 120, amplitude: Double = 45, period: Double = 10800) {
        self.center = center
        self.amplitude = amplitude
        self.period = period
    }

    /// The simulator's own settings (`OscillatingGenerator`), where 0 or nothing means its default.
    init(defaults: UserDefaults) {
        func value(_ key: String, _ fallback: Double) -> Double {
            let stored = defaults.double(forKey: key)
            return stored != 0 ? stored : fallback
        }
        self.init(
            center: value("GlucoseSimulator_CenterValue", 120),
            amplitude: value("GlucoseSimulator_Amplitude", 45),
            period: value("GlucoseSimulator_Period", 10800)
        )
    }

    init?(state: [String: Any]) {
        guard let center = state["center"] as? Double, let amplitude = state["amplitude"] as? Double,
              let period = state["period"] as? Double,
              center.isFinite, amplitude.isFinite, period.isFinite, period > 0
        else { return nil }
        self.init(center: center, amplitude: amplitude, period: period)
    }

    var state: [String: Any] { ["center": center, "amplitude": amplitude, "period": period] }

    /// Within what a sensor can report.
    func mgdl(at date: Date) -> Int {
        let value = center + amplitude * sin(2 * .pi * date.timeIntervalSince1970 / period)
        return Int(min(max(value, 40), 400))
    }

    /// The reading due now: one every 5 minutes by the clock.
    static func readingDate(at now: Date) -> Date {
        Date(timeIntervalSince1970: (now.timeIntervalSince1970 / interval).rounded(.down) * interval)
    }
}
