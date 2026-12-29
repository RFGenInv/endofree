import Foundation

/// Integrates a batted-ball trajectory with drag and Magnus lift.
///
/// Coordinates are feet-facing at the boundary but SI inside: `x` toward right
/// field, `y` toward center field, `z` up, origin at the point of contact.
///
/// The aerodynamic model follows the standard treatment of baseball flight
/// (Adair; Nathan): quadratic drag plus a Magnus force whose lift coefficient
/// is fit to the spin factor S = rω/v. Both coefficients are exposed on
/// `Constants` because they are empirical fits, not laws, and a user comparing
/// against a real fence may want to trim them.
enum TrajectorySolver {

    struct Constants {
        /// Official ball: 5.125 oz, 9.125 in circumference.
        static let massKg = 0.145
        static let radiusM = 0.0369
        static let areaM2 = Double.pi * radiusM * radiusM
        static let gravity = 9.80665

        // Drag is velocity-dependent. A baseball passes through its drag
        // crisis in the middle of the batted-ball speed range, so a single
        // coefficient cannot fit both a 80 mph flare and a 110 mph homer — a
        // constant tuned to one over-flies the other by 40+ ft.
        /// Post-crisis coefficient, approached at high speed.
        static let dragLow = 0.30
        /// Pre-crisis coefficient, approached at low speed.
        static let dragHigh = 0.52
        /// Centre of the transition, m/s.
        static let dragTransitionSpeed = 34.8
        /// How gradual the transition is, m/s.
        static let dragTransitionWidth = 3.0
        /// Spin bleeds off slowly; over a 5 s flight this is a small effect,
        /// but it is cheap to include. Seconds.
        static let spinDecayTau = 30.0
        /// Integration step. 1 ms keeps RK4 error far below the measurement
        /// error of any launch monitor.
        static let dt = 0.001
        static let maxFlightSeconds = 15.0
        /// Contact height above the ground, feet.
        static let contactHeightFeet = 3.0
    }

    struct Input {
        var exitVelocityMPH: Double
        var launchAngleDeg: Double
        var sprayAngleDeg: Double
        var backspinRPM: Double
        var sidespinRPM: Double
        var atmosphere: Atmosphere
        var field: FieldDimensions
    }

    // MARK: - Vector helpers

    private struct V3 {
        var x = 0.0, y = 0.0, z = 0.0
        static func + (a: V3, b: V3) -> V3 { V3(x: a.x + b.x, y: a.y + b.y, z: a.z + b.z) }
        static func * (a: V3, s: Double) -> V3 { V3(x: a.x * s, y: a.y * s, z: a.z * s) }
        var magnitude: Double { (x * x + y * y + z * z).squareRoot() }
        var normalized: V3 {
            let m = magnitude
            return m > 1e-9 ? self * (1 / m) : V3()
        }
        func cross(_ b: V3) -> V3 {
            V3(x: y * b.z - z * b.y, y: z * b.x - x * b.z, z: x * b.y - y * b.x)
        }
    }

    /// The Runge-Kutta weighted average of four slopes: (a + 2b + 2c + d) / 6.
    private static func blend(_ a: V3, _ b: V3, _ c: V3, _ d: V3) -> V3 {
        let middle: V3 = (b + c) * 2
        let ends: V3 = a + d
        return (ends + middle) * (1.0 / 6.0)
    }

    // MARK: - Solve

    static func solve(_ input: Input) -> BattedBallFlight {
        let mphToMS = 0.44704
        let mToFt = 3.280839895

        let speed = max(0, input.exitVelocityMPH) * mphToMS
        let launch = input.launchAngleDeg * .pi / 180
        let spray = input.sprayAngleDeg * .pi / 180

        // Velocity: azimuth measured from center field toward right field.
        var velocity = V3(
            x: speed * cos(launch) * sin(spray),
            y: speed * cos(launch) * cos(spray),
            z: speed * sin(launch)
        )
        var position = V3(x: 0, y: 0, z: Constants.contactHeightFeet / mToFt)

        // Spin axis in field coordinates. The backspin axis is horizontal and
        // perpendicular to the ball's horizontal heading, pointing to the
        // hitter's right, so that ω × v̂ lifts the ball. Sidespin sits on -ẑ so
        // that a positive value pushes the ball toward right field.
        let rightOfHeading = V3(x: cos(spray), y: -sin(spray), z: 0)
        let rpmToRadPerSec = 2 * Double.pi / 60
        var omega = rightOfHeading * (input.backspinRPM * rpmToRadPerSec)
            + V3(x: 0, y: 0, z: -input.sidespinRPM * rpmToRadPerSec)

        let rho = input.atmosphere.densityKgPerM3
        // ½ρA/m appears in both force terms; fold it once.
        let k = 0.5 * rho * Constants.areaM2 / Constants.massKg

        /// Drag coefficient at a given speed: a smooth sigmoid through the
        /// drag crisis, high at low speed and settling to `dragLow` fast.
        func dragCoefficient(atSpeed speed: Double) -> Double {
            let exponent = (speed - Constants.dragTransitionSpeed) / Constants.dragTransitionWidth
            return Constants.dragLow
                + (Constants.dragHigh - Constants.dragLow) / (1 + exp(exponent))
        }

        func acceleration(_ v: V3, omega: V3) -> V3 {
            let speed = v.magnitude
            guard speed > 1e-6 else { return V3(x: 0, y: 0, z: -Constants.gravity) }
            let vHat = v.normalized

            let drag = vHat * (-k * dragCoefficient(atSpeed: speed) * speed * speed)

            // Spin factor S = rω/v drives the lift coefficient.
            let omegaMag = omega.magnitude
            var magnus = V3()
            if omegaMag > 1e-6 {
                let s = Constants.radiusM * omegaMag / speed
                // Nathan's piecewise fit: linear in S while the spin is weak,
                // then a shallower slope once the wake is fully deflected.
                let liftCoefficient = s > 0.1 ? 0.09 + 0.6 * s : 1.6 * s
                let direction = omega.normalized.cross(vHat)
                magnus = direction * (k * liftCoefficient * speed * speed)
            }

            return V3(
                x: drag.x + magnus.x,
                y: drag.y + magnus.y,
                z: drag.z + magnus.z - Constants.gravity
            )
        }

        var path: [FlightPoint] = []
        var apex = position.z
        var t = 0.0
        let dt = Constants.dt
        var sampleCounter = 0
        // ~50 samples/second is plenty for a smooth curve on screen.
        let sampleEvery = Int((0.02 / dt).rounded())

        func record() {
            path.append(FlightPoint(
                x: position.x * mToFt, y: position.y * mToFt, z: position.z * mToFt, t: t
            ))
        }
        record()

        var previous = position
        var landed = false

        while t < Constants.maxFlightSeconds {
            previous = position

            // Classic RK4 on the coupled position/velocity system.
            let k1v = acceleration(velocity, omega: omega)
            let k1x = velocity

            let k2v = acceleration(velocity + k1v * (dt / 2), omega: omega)
            let k2x = velocity + k1v * (dt / 2)

            let k3v = acceleration(velocity + k2v * (dt / 2), omega: omega)
            let k3x = velocity + k2v * (dt / 2)

            let k4v = acceleration(velocity + k3v * dt, omega: omega)
            let k4x = velocity + k3v * dt

            velocity = velocity + blend(k1v, k2v, k3v, k4v) * dt
            position = position + blend(k1x, k2x, k3x, k4x) * dt
            omega = omega * exp(-dt / Constants.spinDecayTau)
            t += dt

            apex = max(apex, position.z)
            sampleCounter += 1
            if sampleCounter % sampleEvery == 0 { record() }

            if position.z <= 0 {
                // Land exactly on the ground rather than a step past it.
                let span = previous.z - position.z
                let fraction = span > 1e-9 ? previous.z / span : 0
                position = V3(
                    x: previous.x + (position.x - previous.x) * fraction,
                    y: previous.y + (position.y - previous.y) * fraction,
                    z: 0
                )
                t -= dt * (1 - fraction)
                landed = true
                record()
                break
            }
        }
        if !landed { record() }

        let landingX = position.x * mToFt
        let landingY = position.y * mToFt
        let carry = (landingX * landingX + landingY * landingY).squareRoot()

        // A ball that starts fair can curve foul, so judge where it comes down.
        let landingAngle = atan2(landingX, landingY) * 180 / .pi
        let isFoul = carry > 1 ? abs(landingAngle) > 45 : abs(input.sprayAngleDeg) > 45
        let isHomeRun = !isFoul && clearsFence(path: path, field: input.field)

        return BattedBallFlight(
            carryFeet: carry,
            distanceFeet: carry,
            landingX: landingX,
            landingY: landingY,
            apexFeet: apex * mToFt,
            hangTimeSeconds: t,
            path: path,
            isHomeRun: isHomeRun,
            isFoul: isFoul
        )
    }

    /// Walks the sampled path and asks, at the moment the ball crosses the
    /// fence's ground distance, whether it was still above the wall.
    private static func clearsFence(path: [FlightPoint], field: FieldDimensions) -> Bool {
        for point in path {
            let ground = (point.x * point.x + point.y * point.y).squareRoot()
            let angle = atan2(point.x, point.y) * 180 / .pi
            guard abs(angle) <= 45 else { continue }
            if ground >= field.fenceDistance(atSprayAngle: angle) {
                return point.z > field.fenceHeightFeet
            }
        }
        return false
    }
}
