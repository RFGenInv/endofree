import Foundation

/// One batted ball, in baseball language, with its computed flight.
struct BaseballSwing: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var timestamp: Date = Date()

    // MARK: Measured

    /// Exit velocity, mph. The Mevo+ ball speed, renamed.
    var exitVelocityMPH: Double
    /// Launch angle, degrees. Positive is up; negative is a chopper into the dirt.
    var launchAngleDeg: Double
    /// Spray angle, degrees. Negative pulls to left field, positive to right,
    /// so a ±45° range spans foul pole to foul pole regardless of handedness.
    var sprayAngleDeg: Double
    /// Bat speed, mph, if the unit saw the bat.
    var batSpeedMPH: Double?
    /// Backspin, rpm. Drives how far a fly ball carries.
    var backspinRPM: Double?
    /// Sidespin, rpm. Positive curves the ball toward right field.
    var sidespinRPM: Double?

    // MARK: Computed flight

    /// Result of integrating the trajectory. Filled in at capture time so the
    /// spray chart never has to recompute while scrolling.
    var flight: BattedBallFlight

    // MARK: Provenance

    /// Where the numbers came from, so demo data is never mistaken for real data.
    var source: SwingSource = .device
    /// The untouched reading, kept for re-analysis if the decoder improves.
    var rawReading: LaunchMonitorReading?

    enum SwingSource: String, Codable {
        case device, simulated, manual
    }

    /// Smash factor: exit velocity over bat speed. Above ~1.5 for a bat usually
    /// means the radar picked up something other than the barrel, not a great swing.
    var smashFactor: Double? {
        guard let bat = batSpeedMPH, bat > 5 else { return nil }
        return exitVelocityMPH / bat
    }

    /// The Mevo+ expects a club, not a bat. Bat readings are plausible but
    /// unverified, so the UI marks them rather than presenting them as truth.
    var batSpeedIsReliable: Bool {
        guard let sf = smashFactor else { return false }
        return sf > 0.9 && sf < 1.6
    }

    /// Statcast's definition: exit velocity ≥ 95 mph and launch angle 8–32°.
    var isBarrel: Bool {
        BarrelClassifier.isBarrel(exitVelocity: exitVelocityMPH, launchAngle: launchAngleDeg)
    }

    var battedBallType: BattedBallType {
        BattedBallType(launchAngle: launchAngleDeg)
    }

    var field: FieldThird {
        FieldThird(sprayAngle: sprayAngleDeg)
    }
}

/// Statcast's launch-angle buckets.
enum BattedBallType: String, Codable, CaseIterable {
    case groundBall = "Ground Ball"
    case lineDrive  = "Line Drive"
    case flyBall    = "Fly Ball"
    case popup      = "Pop Up"

    init(launchAngle: Double) {
        switch launchAngle {
        case ..<10:     self = .groundBall
        case 10..<25:   self = .lineDrive
        case 25..<50:   self = .flyBall
        default:        self = .popup
        }
    }

    var symbol: String {
        switch self {
        case .groundBall: "arrow.down.right"
        case .lineDrive:  "arrow.right"
        case .flyBall:    "arrow.up.right"
        case .popup:      "arrow.up"
        }
    }
}

/// Which third of the field the ball went to. Handedness is applied upstream so
/// "pull" is always the same side for a given hitter.
enum FieldThird: String, Codable, CaseIterable {
    case left = "Left", center = "Center", right = "Right"

    init(sprayAngle: Double) {
        switch sprayAngle {
        case ..<(-15): self = .left
        case 15...:    self = .right
        default:       self = .center
        }
    }
}

enum BarrelClassifier {
    /// Statcast barrels start at 98 mph / 26–30° and the window widens with
    /// speed. This is the widely used simplification of that rule.
    static func isBarrel(exitVelocity: Double, launchAngle: Double) -> Bool {
        guard exitVelocity >= 98 else { return false }
        let widening = (exitVelocity - 98) * 1.0
        let low = max(8.0, 26 - widening)
        let high = min(50.0, 30 + widening)
        return launchAngle >= low && launchAngle <= high
    }
}
