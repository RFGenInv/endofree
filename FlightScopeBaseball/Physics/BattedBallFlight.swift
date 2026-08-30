import Foundation

/// A point on the ball's path, in feet, in field coordinates:
/// `x` positive toward right field, `y` positive toward center, `z` up.
struct FlightPoint: Codable, Hashable {
    var x: Double, y: Double, z: Double, t: Double
}

/// Everything the trajectory integrator produces for one batted ball.
struct BattedBallFlight: Codable, Hashable {
    /// Ground distance from home plate to where it lands, feet.
    var carryFeet: Double
    /// Straight-line distance including the lateral offset, feet. This is the
    /// number that should be compared against fence distances.
    var distanceFeet: Double
    /// Landing point, feet, same coordinate frame as `FlightPoint`.
    var landingX: Double
    var landingY: Double
    /// Peak height, feet.
    var apexFeet: Double
    /// Time from contact to landing, seconds.
    var hangTimeSeconds: Double
    /// Sampled path for drawing. Decimated; not every integration step.
    var path: [FlightPoint]
    /// True if the ball cleared the configured fence before touching down.
    var isHomeRun: Bool
    /// True if it landed outside the foul lines.
    var isFoul: Bool

    static let zero = BattedBallFlight(
        carryFeet: 0, distanceFeet: 0, landingX: 0, landingY: 0,
        apexFeet: 0, hangTimeSeconds: 0, path: [], isHomeRun: false, isFoul: false
    )
}
