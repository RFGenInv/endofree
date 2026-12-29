import Foundation
import Combine
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// Ties the three moving parts together: where readings come from (Mevo+ or
/// simulator), who is hitting (`ProfileStore`), and where swings go
/// (`SessionStore`).
@MainActor
final class AppModel: ObservableObject {
    let connection: MevoConnection
    let profiles: ProfileStore
    let store: SessionStore
    let simulator: SwingSimulator

    /// The most recent swing, held separately so the live screen can animate it
    /// without digging through the session.
    @Published private(set) var latestSwing: BaseballSwing?
    private var cancellables = Set<AnyCancellable>()

    init() {
        let profiles = ProfileStore()
        self.profiles = profiles
        self.connection = MevoConnection()
        self.store = SessionStore()
        self.simulator = SwingSimulator()

        // Both sources live on the main actor and send from it.
        connection.readings
            .sink { [weak self] reading in
                MainActor.assumeIsolated { self?.handle(reading, source: .device) }
            }
            .store(in: &cancellables)

        simulator.readings
            .sink { [weak self] reading in
                MainActor.assumeIsolated { self?.handle(reading, source: .simulated) }
            }
            .store(in: &cancellables)

        #if DEBUG
        // Fills the app with made-up swings for the automated screenshots.
        if UserDefaults.standard.bool(forKey: "demoSwings") {
            store.startSession(named: "Demo session")
            for _ in 0..<24 { simulator.fireOnce() }
        }
        #endif
    }

    private func handle(_ reading: LaunchMonitorReading, source: BaseballSwing.SwingSource) {
        guard let swing = SwingBuilder.makeSwing(
            from: reading, profile: profiles.hitter, source: source
        ) else { return }
        latestSwing = swing
        store.record(swing)
        Haptics.impact()
    }

    /// Adds a swing the user typed in by hand — useful for logging a ball the
    /// unit missed, and for trying the app out before any device is paired.
    func recordManualSwing(exitVelocity: Double, launchAngle: Double, sprayAngle: Double) {
        var reading = LaunchMonitorReading()
        reading.ballSpeedMPH = exitVelocity
        reading.verticalLaunchDeg = launchAngle
        reading.horizontalLaunchDeg = sprayAngle
        guard let swing = SwingBuilder.makeSwing(
            from: reading, profile: profiles.hitter, source: .manual
        ) else { return }
        latestSwing = swing
        store.record(swing)
    }

    /// Applies a profile change and brings stored swings along with it.
    func applyProfileChange(_ change: (inout HitterProfile) -> Void) {
        change(&profiles.hitter)
        store.recomputeAllFlights(with: profiles.hitter)
        if let latest = latestSwing {
            latestSwing = SwingBuilder.recompute(latest, profile: profiles.hitter)
        }
    }
}

enum Haptics {
    @MainActor
    static func impact() {
        #if canImport(UIKit)
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        #endif
    }
}
