import Foundation
import Testing
@testable import Trio

@Suite("Pod-only test app's pretend glucose") struct PretendGlucoseTests {
    private func emptyDefaults() -> UserDefaults {
        let name = "PretendGlucoseTests-\(UUID().uuidString)"
        return UserDefaults(suiteName: name)!
    }

    /// The same test runs in both apps: only the one with the test app's own ID may hand over pretend glucose.
    @Test("Only the test app hands over pretend glucose") func onlyInTestApp() {
        let isTestApp = Bundle.main.bundleIdentifier?.hasSuffix(".watchtesttrio") ?? false
        #expect(PretendCGM.isAllowed == isTestApp)
        #expect((PretendCGM.handOverState(isSimulator: true) != nil) == isTestApp)
    }

    @Test("The test app hands it over only for the Glucose Simulator") func onlyForSimulator() {
        #expect(PretendCGM.handOverState(isSimulator: false, allowed: true) == nil)
        #expect(PretendCGM.handOverState(isSimulator: true, allowed: false) == nil)
        #expect(PretendCGM.handOverState(isSimulator: true, allowed: true) != nil)
    }

    @Test("The curve survives the trip to the watch") func roundTrip() throws {
        let defaults = emptyDefaults()
        defaults.set(150.0, forKey: "GlucoseSimulator_CenterValue")
        defaults.set(20.0, forKey: "GlucoseSimulator_Amplitude")
        let state = try #require(PretendCGM.handOverState(isSimulator: true, allowed: true, defaults: defaults))
        let data = try PropertyListSerialization.data(fromPropertyList: state, format: .binary, options: 0)
        let back = try #require(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        #expect(PretendGlucoseCurve(state: back) == PretendGlucoseCurve(center: 150, amplitude: 20, period: 10800))
    }

    @Test("The default curve runs between 75 and 165") func range() {
        let curve = PretendGlucoseCurve(defaults: emptyDefaults())
        let values = stride(from: 0.0, to: 10800, by: 300).map { curve.mgdl(at: Date(timeIntervalSince1970: $0)) }
        #expect(values.min() == 75)
        #expect(values.max() == 165)
    }

    @Test("Values stay within a sensor's range, and a broken state is refused") func limits() {
        let wild = PretendGlucoseCurve(center: 120, amplitude: 5000)
        #expect(wild.mgdl(at: Date(timeIntervalSince1970: 2700)) == 400)
        #expect(wild.mgdl(at: Date(timeIntervalSince1970: 8100)) == 40)
        #expect(PretendGlucoseCurve(state: [:]) == nil)
        #expect(PretendGlucoseCurve(state: ["center": 120.0, "amplitude": 45.0, "period": 0.0]) == nil)
    }

    @Test("One reading every 5 minutes") func cadence() {
        let t = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(PretendGlucoseCurve.readingDate(at: t.addingTimeInterval(299)) == t)
        #expect(PretendGlucoseCurve.readingDate(at: t.addingTimeInterval(300)) == t.addingTimeInterval(300))
    }
}
