import Foundation

/// Turns a raw launch-monitor reading into a finished `BaseballSwing`:
/// renames the metrics, applies the hitter's aim calibration, splits total
/// spin into back/side components, and integrates the flight.
enum SwingBuilder {

    static func makeSwing(
        from reading: LaunchMonitorReading,
        profile: HitterProfile,
        source: BaseballSwing.SwingSource = .device
    ) -> BaseballSwing? {
        guard reading.hasBallSpeed, let ballSpeed = reading.ballSpeedMPH else { return nil }

        let launch = reading.verticalLaunchDeg ?? 0

        var spray = reading.horizontalLaunchDeg ?? 0
        if profile.mirrorSpray { spray = -spray }
        spray += profile.sprayOffsetDeg
        spray = max(-90, min(90, spray))

        // Total spin + axis tilt -> backspin / sidespin components. A positive
        // axis tilts the ball's spin to the right, which curves it to right field.
        let totalSpin = reading.spinRateRPM
        let axis = (reading.spinAxisDeg ?? 0) * .pi / 180
        let backspin: Double
        let sidespin: Double
        if let total = totalSpin, total > 0 {
            backspin = total * cos(axis)
            sidespin = total * sin(axis)
        } else {
            // No sticker on the ball, no spin reading. Fall back to an assumed
            // backspin so the carry estimate is still in the right neighbourhood.
            backspin = profile.assumedBackspinRPM
            sidespin = 0
        }

        let flight = TrajectorySolver.solve(.init(
            exitVelocityMPH: ballSpeed,
            launchAngleDeg: launch,
            sprayAngleDeg: spray,
            backspinRPM: backspin,
            sidespinRPM: sidespin,
            atmosphere: profile.atmosphere,
            field: profile.field
        ))

        return BaseballSwing(
            exitVelocityMPH: ballSpeed,
            launchAngleDeg: launch,
            sprayAngleDeg: spray,
            batSpeedMPH: reading.clubSpeedMPH,
            backspinRPM: totalSpin == nil ? nil : backspin,
            sidespinRPM: totalSpin == nil ? nil : sidespin,
            flight: flight,
            source: source,
            rawReading: reading
        )
    }

    /// Recomputes a stored swing's flight — used when the hitter changes park,
    /// altitude, or aim calibration and expects the chart to update.
    static func recomputeFlight(for swing: BaseballSwing, profile: HitterProfile) -> BaseballSwing {
        var updated = swing
        updated.flight = TrajectorySolver.solve(.init(
            exitVelocityMPH: swing.exitVelocityMPH,
            launchAngleDeg: swing.launchAngleDeg,
            sprayAngleDeg: swing.sprayAngleDeg,
            backspinRPM: swing.backspinRPM ?? profile.assumedBackspinRPM,
            sidespinRPM: swing.sidespinRPM ?? 0,
            atmosphere: profile.atmosphere,
            field: profile.field
        ))
        return updated
    }
}
