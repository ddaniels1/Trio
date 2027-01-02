#if POD_ONLY_TEST
    import Foundation
    import LoopKit

    /// The watch's sensor in the pod-only test app: a reading every 5 minutes from `PretendGlucoseCurve`, through the
    /// same delegate call as a G7's. It has no Bluetooth, so it can't wake a suspended app, and a reading missed while
    /// Trio slept stays missed: the gap shows that the watch was asleep.
    final class PretendCGMManager: CGMManager, PluginConfigurationSharing {
        private let curve: PretendGlucoseCurve
        private var timer: DispatchSourceTimer?
        private var lastReadingDate: Date?

        private init(curve: PretendGlucoseCurve) {
            self.curve = curve
        }

        convenience init?(rawState: RawStateValue) {
            guard let curve = PretendGlucoseCurve(state: rawState) else { return nil }
            self.init(curve: curve)
        }

        convenience init?(adopting configuration: SharedPluginConfiguration, localState _: [String: Any]?) {
            self.init(rawState: configuration.state)
        }

        deinit { timer?.cancel() }

        var rawState: RawStateValue { curve.state }

        func exportConfiguration() -> SharedPluginConfiguration {
            SharedPluginConfiguration(managerIdentifier: pluginIdentifier, asOf: Date(), state: curve.state)
        }

        /// Reads only while someone listens; watch mode takes the delegate away at the hand-back.
        weak var cgmManagerDelegate: CGMManagerDelegate? {
            didSet {
                timer?.cancel()
                timer = nil
                guard cgmManagerDelegate != nil else { return }
                let timer = DispatchSource.makeTimerSource(queue: .main)
                timer.schedule(deadline: .now() + 2, repeating: 10)
                timer.setEventHandler { [weak self] in self?.readIfDue() }
                timer.resume()
                self.timer = timer
            }
        }

        private func readIfDue() {
            let date = PretendGlucoseCurve.readingDate(at: Date())
            guard date != lastReadingDate, let delegate = cgmManagerDelegate else { return }
            lastReadingDate = date
            let sample = NewGlucoseSample(
                date: date,
                quantity: LoopQuantity(unit: .milligramsPerDeciliter, doubleValue: Double(curve.mgdl(at: date))),
                condition: nil,
                trend: .flat,
                trendRate: nil,
                isDisplayOnly: false,
                wasUserEntered: false,
                syncIdentifier: "pretend-\(Int64(date.timeIntervalSince1970))"
            )
            Task { await delegate.cgmManager(self, hasNew: .newData([sample])) }
        }

        func fetchNewDataIfNeeded(_ completion: @escaping (CGMReadingResult) -> Void) {
            DispatchQueue.main.async { [weak self] in
                self?.readIfDue()
                completion(.noData)
            }
        }

        let pluginIdentifier = PretendCGM.managerIdentifier
        let localizedTitle = "Pretend Glucose"
        var debugDescription: String { "PretendCGMManager \(curve)" }
        let isOnboarded = true
        let inSignalLoss = false
        let isInoperable = false
        let providesBLEHeartbeat = false
        let managedDataInterval: TimeInterval? = nil
        let shouldSyncToRemoteService = false
        let glucoseDisplay: GlucoseDisplayable? = nil
        var cgmManagerStatus: CGMManagerStatus { CGMManagerStatus(hasValidSensorSession: true, device: nil) }

        func markAsDepedency(_: Bool) {}
        func acknowledgeAlert(alertIdentifier _: LoopKit.Alert.AlertIdentifier) async throws {}
        func getSoundBaseURL() -> URL? { nil }
        func getSounds() -> [LoopKit.Alert.Sound] { [] }
    }
#endif
