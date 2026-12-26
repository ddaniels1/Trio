/// The version of this fork's own changes, shown in Settings below the official Trio release.
/// Trio's own version number stays as upstream sets it, because TestFlight and the release
/// notes both rely on it.
///
/// To release new changes of ours, add an entry at the top of `releases`. The current version
/// and the notes in Settings both come from it.
enum OliviaVersion {
    struct Release: Identifiable {
        let version: String
        let date: String
        /// The official Trio version this one is built on.
        let trioVersion: String
        let features: [Feature]

        var id: String { version }
    }

    struct Feature: Identifiable {
        let title: String
        let detail: String
        let icon: String

        var id: String { title }
    }

    static var current: Release { releases[0] }

    /// Newest first.
    static let releases: [Release] = [
        Release(
            version: "1.1",
            date: "December 25, 2026",
            trioVersion: "1.1.0",
            features: [
                Feature(
                    title: "Water mode on Apple Watch",
                    detail: "Tap the drop on the watch's main screen. The watch taps your wrist 30 seconds before a glucose reading is due, so you have time to lift your arm out of the water.",
                    icon: "drop.fill"
                ),
                Feature(
                    title: "Every 5, 10, 15 or 30 minutes",
                    detail: "Below 100 mg/dL and dropping, or after a missed reading, it goes back to every 5 minutes by itself.",
                    icon: "timer"
                ),
                Feature(
                    title: "Snooze for 30 minutes",
                    detail: "Snoozing pauses only the water mode taps. Low glucose alarms still work.",
                    icon: "bell.slash.fill"
                )
            ]
        ),
        Release(
            version: "1.0",
            date: "December 22, 2026",
            trioVersion: "1.1.0",
            features: [
                Feature(
                    title: "Remind Me to Eat is always there",
                    detail: "The meal reminder shows on the bolus screen without turning it on in Settings. It starts unticked, so you choose when to use it.",
                    icon: "fork.knife"
                ),
                Feature(
                    title: "8 minutes, on one line",
                    detail: "Ticking the reminder sets 8 minutes. Tap the time to open the wheel and pick another. The button to log carbs or give the bolus stays in view.",
                    icon: "timer"
                ),
                Feature(
                    title: "Glucose and meal timer together",
                    detail: "While the meal timer is running, the top of the screen shows glucose on the left and the countdown on the right.",
                    icon: "platter.filled.top.iphone"
                ),
                Feature(
                    title: "Live Activities on",
                    detail: "Glucose shows on the Lock Screen and at the top of the screen from the start. You can turn it off in Settings.",
                    icon: "bell.badge"
                ),
                Feature(
                    title: "Olivia release notes",
                    detail: "Settings shows which Olivia version you have and what each one added.",
                    icon: "list.bullet.rectangle"
                )
            ]
        )
    ]
}
