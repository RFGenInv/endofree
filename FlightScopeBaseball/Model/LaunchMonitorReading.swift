import Foundation

/// A raw, sport-agnostic reading as it comes off a Doppler launch monitor.
///
/// The Mevo+ is a golf device: it reports *ball speed*, *vertical launch*,
/// *horizontal launch*, *spin rate*, *spin axis*, and *club head speed*.
/// None of those names mean anything to a hitter, so this type stays in the
/// launch-monitor vocabulary and `BaseballSwing` does the translation. Keeping
/// the two apart means a decoder change never leaks into the baseball UI.
struct LaunchMonitorReading: Codable, Hashable {
    /// Speed of the ball immediately after impact, mph. Becomes exit velocity.
    var ballSpeedMPH: Double?
    /// Vertical launch angle, degrees. Positive is up.
    var verticalLaunchDeg: Double?
    /// Horizontal launch angle, degrees. Positive is right of the target line.
    var horizontalLaunchDeg: Double?
    /// Total spin, rpm.
    var spinRateRPM: Double?
    /// Spin axis tilt, degrees. Positive tilts the axis to the right, which
    /// curves the ball right (slice for a golfer, slice/fade for a hitter).
    var spinAxisDeg: Double?
    /// Club head speed, mph. With a bat in the beam this reads as bat speed,
    /// though see `BaseballSwing.batSpeedIsReliable`.
    var clubSpeedMPH: Double?
    /// Carry distance as computed by the device itself, yards. We recompute
    /// carry with baseball physics and ignore this, but keep it for diagnostics.
    var deviceCarryYards: Double?

    /// Anything the decoder recognised but that has no first-class field yet.
    /// Survives round-trips so an early capture is never lossy.
    var extras: [String: Double] = [:]

    static let empty = LaunchMonitorReading()

    init() {}

    /// Hand-written so that every field is optional on the way in. Synthesized
    /// `Codable` treats a non-optional property as required even when it has a
    /// default, which would make a capture written by an older build
    /// undecodable the moment a field is added.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        ballSpeedMPH = try container.decodeIfPresent(Double.self, forKey: .ballSpeedMPH)
        verticalLaunchDeg = try container.decodeIfPresent(Double.self, forKey: .verticalLaunchDeg)
        horizontalLaunchDeg = try container.decodeIfPresent(Double.self, forKey: .horizontalLaunchDeg)
        spinRateRPM = try container.decodeIfPresent(Double.self, forKey: .spinRateRPM)
        spinAxisDeg = try container.decodeIfPresent(Double.self, forKey: .spinAxisDeg)
        clubSpeedMPH = try container.decodeIfPresent(Double.self, forKey: .clubSpeedMPH)
        deviceCarryYards = try container.decodeIfPresent(Double.self, forKey: .deviceCarryYards)
        extras = try container.decodeIfPresent([String: Double].self, forKey: .extras) ?? [:]
    }

    /// A reading is worth promoting to a swing only if we at least know how
    /// fast the ball left. Everything else the physics model can default.
    var hasBallSpeed: Bool { (ballSpeedMPH ?? 0) > 1 }
}
