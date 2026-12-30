import Foundation

/// Turns a raw launch-monitor reading into a finished `BaseballSwing`:
/// renames the metrics, applies the hitter's aim calibration, splits total
/// spin into back/side components, and integrates the flight.
enum SwingBuilder {
    /// The unit judges spin with a golf ball in mind. No batted baseball spins
    /// this fast, so anything above it is a misread, not a measurement.
    static let maxPlausibleSpinRPM = 6000.0

    static func makeSwing(
        from reading: LaunchMonitorReading,
        profile: HitterProfile,
        source: BaseballSwing.SwingSource = .device
    ) -> BaseballSwing? {
        guard reading.hasBallSpeed, let exitVelocity = reading.ballSpeedMPH else { return nil }

        // Aim calibration corrects the radar, so it must not bend a direction
        // the hitter typed in.
        var spray = reading.horizontalLaunchDeg ?? 0
        if source != .manual {
            if profile.mirrorSpray { spray = -spray }
            spray += profile.sprayOffsetDeg
        }
        spray = max(-90, min(90, spray))

        // Total spin + axis tilt -> backspin / sidespin. A positive axis
        // curves the ball toward right field.
        var measuredSpin: (back: Double, side: Double)?
        if let total = reading.spinRateRPM, total > 0, total <= maxPlausibleSpinRPM {
            let axis = (reading.spinAxisDeg ?? 0) * .pi / 180
            measuredSpin = (total * cos(axis), total * sin(axis))
        }

        let launch = reading.verticalLaunchDeg ?? 0
        let flight = TrajectorySolver.solve(.init(
            exitVelocityMPH: exitVelocity,
            launchAngleDeg: launch,
            sprayAngleDeg: spray,
            backspinRPM: measuredSpin?.back ?? profile.assumedBackspin(atExitVelocity: exitVelocity),
            sidespinRPM: measuredSpin?.side ?? 0,
            atmosphere: profile.atmosphere,
            field: profile.field
        ))

        return BaseballSwing(
            exitVelocityMPH: exitVelocity,
            launchAngleDeg: launch,
            sprayAngleDeg: spray,
            batSpeedMPH: reading.clubSpeedMPH,
            backspinRPM: measuredSpin?.back,
            sidespinRPM: measuredSpin?.side,
            flight: flight,
            source: source,
            rawReading: reading
        )
    }

    /// Rebuilds a stored swing from its original reading when the hitter
    /// changes the park, the weather or the aim calibration.
    static func recompute(_ swing: BaseballSwing, profile: HitterProfile) -> BaseballSwing {
        guard let reading = swing.rawReading,
              var updated = makeSwing(from: reading, profile: profile, source: swing.source)
        else { return swing }
        updated.id = swing.id
        updated.timestamp = swing.timestamp
        return updated
    }
}
