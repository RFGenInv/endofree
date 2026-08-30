import Foundation
import Combine
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// Ties the three moving parts together: where readings come from (radio or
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
    /// Set when a frame decodes to something the physics can't use, so the
    /// capture lab can say *why* nothing showed up.
    @Published private(set) var lastDecodeFailure: String?

    private var cancellables = Set<AnyCancellable>()

    init() {
        let profiles = ProfileStore()
        self.profiles = profiles
        self.connection = MevoConnection(profile: profiles.bleProfile)
        self.store = SessionStore()
        self.simulator = SwingSimulator()

        // Combine delivers on whatever thread the publisher fired from, but
        // every field these touch is main-actor state, so hop explicitly
        // rather than relying on the emitting side to already be on main.
        connection.readings
            .sink { [weak self] reading in
                Task { @MainActor in self?.handle(reading, source: .device) }
            }
            .store(in: &cancellables)

        simulator.readings
            .sink { [weak self] reading in
                Task { @MainActor in self?.handle(reading, source: .simulated) }
            }
            .store(in: &cancellables)

        // The BLE profile is edited in Settings but lives on the connection;
        // keep them in step rather than making callers remember to sync.
        profiles.$bleProfile
            .sink { [weak self] profile in
                Task { @MainActor in self?.connection.profile = profile }
            }
            .store(in: &cancellables)
    }

    private func handle(_ reading: LaunchMonitorReading, source: BaseballSwing.SwingSource) {
        guard let swing = SwingBuilder.makeSwing(
            from: reading, profile: profiles.hitter, source: source
        ) else {
            lastDecodeFailure = "Frame decoded, but no usable ball speed was found."
            return
        }
        lastDecodeFailure = nil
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
            latestSwing = SwingBuilder.recomputeFlight(for: latest, profile: profiles.hitter)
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
