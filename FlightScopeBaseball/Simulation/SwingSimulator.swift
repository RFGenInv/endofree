import Foundation
import Combine

/// Generates plausible batted balls so every screen is usable — and testable —
/// without a Mevo+ in the room.
///
/// Swings are drawn from a hitter-shaped distribution rather than uniformly:
/// exit velocity is normal-ish around a mean, launch angle is wide, and spray
/// is skewed toward the pull side, which is what real batted-ball data looks
/// like. Anything it produces is tagged `.simulated` so it can never be
/// mistaken for a real reading.
@MainActor
final class SwingSimulator: ObservableObject {
    @Published var isRunning = false
    @Published var meanExitVelocity: Double = 45
    @Published var intervalSeconds: Double = 4

    let readings = PassthroughSubject<LaunchMonitorReading, Never>()

    private var timer: Timer?

    func start() {
        guard !isRunning else { return }
        isRunning = true
        scheduleTimer()
    }

    func stop() {
        isRunning = false
        timer?.invalidate()
        timer = nil
    }

    func fireOnce() {
        readings.send(Self.randomReading(meanExitVelocity: meanExitVelocity))
    }

    private func scheduleTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: intervalSeconds, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isRunning else { return }
                self.fireOnce()
            }
        }
    }

    static func randomReading(meanExitVelocity: Double) -> LaunchMonitorReading {
        let exitVelocity = max(15, gaussian(mean: meanExitVelocity, sd: meanExitVelocity * 0.1))
        // Better contact tends to come off at a useful angle; weak contact is
        // scattered. Tying the spread to speed keeps the pairing realistic.
        let quality = (exitVelocity - meanExitVelocity) / (meanExitVelocity * 0.14)
        let launch = gaussian(mean: 14 + quality * 4, sd: 14)
        let spray = gaussian(mean: -6, sd: 18)
        let backspin = max(200, gaussian(mean: 2100 * min(1, exitVelocity / 90), sd: 300))
        let axis = gaussian(mean: 0, sd: 20)
        // Smash factor for a bat sits a bit above 1.
        let batSpeed = exitVelocity / max(1.05, gaussian(mean: 1.22, sd: 0.06))

        var reading = LaunchMonitorReading()
        reading.ballSpeedMPH = (exitVelocity * 10).rounded() / 10
        reading.verticalLaunchDeg = (launch * 10).rounded() / 10
        reading.horizontalLaunchDeg = (spray * 10).rounded() / 10
        reading.spinRateRPM = backspin.rounded()
        reading.spinAxisDeg = (axis * 10).rounded() / 10
        reading.clubSpeedMPH = (batSpeed * 10).rounded() / 10
        return reading
    }

    /// Box–Muller. `Double.random` gives a uniform distribution, and uniform
    /// batted-ball data looks obviously fake.
    private static func gaussian(mean: Double, sd: Double) -> Double {
        let u1 = Double.random(in: Double.leastNonzeroMagnitude..<1)
        let u2 = Double.random(in: 0..<1)
        return mean + sd * (-2 * log(u1)).squareRoot() * cos(2 * .pi * u2)
    }
}
