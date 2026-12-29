import Foundation

/// Everything the unit reported about one hit, before any baseball maths.
///
/// Metric units and the device's own signs (positive = left) are converted
/// here, once, so nothing downstream has to know about them.
struct MevoShot: Equatable {
    /// 0xD4: the full result. Its flight numbers model a golf ball.
    struct Full: Equatable {
        var ballSpeed: Double      // m/s
        var azimuth: Double        // degrees, positive = left
        var elevation: Double      // degrees
        var backspin: Int
        var sidespin: Int          // positive curves left

        init?(payload p: [UInt8]) {
            guard p.count >= 157,
                  let speed = p.int24(at: 16), let azimuth = p.int24(at: 19),
                  let elevation = p.int24(at: 22),
                  let back = p.int24(at: 43), let side = p.int24(at: 46) else { return nil }
            ballSpeed = Double(speed) / 1000
            self.azimuth = Double(azimuth) / 1000
            self.elevation = Double(elevation) / 1000
            backspin = back
            sidespin = side
        }
    }

    /// 0xE8: the early result, sent first. A shot into a net can have a valid
    /// early result and a failed full one.
    struct Early: Equatable {
        var ballSpeed: Double
        var azimuth: Double
        var elevation: Double

        init?(payload p: [UInt8]) {
            guard p.count >= 94, let speed = p.int24(at: 7),
                  let elevation = p.int24(at: 22), let azimuth = p.int24(at: 25) else { return nil }
            ballSpeed = Double(speed) / 1000
            self.elevation = Double(elevation) / 1000
            self.azimuth = Double(azimuth) / 1000
        }
    }

    var full: Full?
    var early: Early?
    /// 0xED: speed of whatever was swung, m/s.
    var clubSpeed: Double?
    /// 0xEF: false when the unit guessed the spin from its golf model.
    var spinWasMeasured: Bool?

    mutating func absorb(_ frame: MevoFrame) {
        let p = frame.payload
        switch frame.type {
        case MevoType.fullResult:
            full = Full(payload: p) ?? full
        case MevoType.earlyResult:
            early = Early(payload: p) ?? early
        case MevoType.clubResult:
            if p.count >= 167, let speed = p.int24(at: 5), speed > 0 { clubSpeed = Double(speed) / 100 }
        case MevoType.spinResult:
            if p.count >= 138, let flags = p.int24(at: 123) { spinWasMeasured = flags & 0x04 == 0 }
        default:
            break
        }
    }

    /// Nothing more is expected that would change the reading.
    var isComplete: Bool {
        (full?.ballSpeed ?? 0) > 0 && spinWasMeasured != nil && clubSpeed != nil
    }

    /// The hit as a launch-monitor reading, or nil when the unit triggered
    /// but never tracked the ball.
    var reading: LaunchMonitorReading? {
        let mphPerMS = 2.2369362920544
        var reading = LaunchMonitorReading()
        reading.clubSpeedMPH = clubSpeed.map { $0 * mphPerMS }

        if let full, full.ballSpeed > 0 {
            reading.ballSpeedMPH = full.ballSpeed * mphPerMS
            reading.verticalLaunchDeg = full.elevation
            reading.horizontalLaunchDeg = -full.azimuth
            if spinWasMeasured == true {
                // Rebuild total spin + axis from the two components, flipping
                // sidespin to positive = right.
                let back = Double(full.backspin), side = -Double(full.sidespin)
                reading.spinRateRPM = (back * back + side * side).squareRoot()
                reading.spinAxisDeg = atan2(side, back) * 180 / .pi
            }
        } else if let early, early.ballSpeed > 0 {
            reading.ballSpeedMPH = early.ballSpeed * mphPerMS
            reading.verticalLaunchDeg = early.elevation
            reading.horizontalLaunchDeg = -early.azimuth
            reading.isPreliminary = true
        } else {
            return nil
        }
        return reading
    }
}
