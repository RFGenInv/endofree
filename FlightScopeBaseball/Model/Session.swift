import Foundation

/// One round of hitting.
struct Session: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var name: String
    var startedAt: Date = Date()
    var endedAt: Date?
    var swings: [BaseballSwing] = []
    var notes: String = ""

    var isActive: Bool { endedAt == nil }

    func stats(for level: HitterLevel) -> SessionStats { SessionStats(swings: swings, level: level) }

    static func defaultName(for date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM d, h:mm a"
        return formatter.string(from: date)
    }
}

/// Aggregates for a set of swings. Computed on demand; sessions stay small
/// enough (a few hundred swings) that caching would cost more than it saves.
struct SessionStats {
    let swings: [BaseballSwing]
    let level: HitterLevel

    var count: Int { swings.count }

    var avgExitVelocity: Double? { average(swings.map(\.exitVelocityMPH)) }
    var maxExitVelocity: Double? { swings.map(\.exitVelocityMPH).max() }
    var avgLaunchAngle: Double? { average(swings.map(\.launchAngleDeg)) }
    var avgDistance: Double? { average(swings.map(\.flight.carryFeet)) }
    var maxDistance: Double? { swings.map(\.flight.carryFeet).max() }
    var avgBatSpeed: Double? { average(swings.compactMap(\.batSpeedMPH)) }

    /// Share of balls at or above the level's hard-hit speed.
    var hardHitRate: Double? {
        guard !swings.isEmpty else { return nil }
        return Double(swings.filter(level.isHardHit).count) / Double(count)
    }

    var greatHitRate: Double? {
        guard !swings.isEmpty else { return nil }
        return Double(swings.filter(level.isGreatHit).count) / Double(count)
    }

    /// The top 50% of exit velocities, which is a more stable measure of a
    /// hitter's power than either the average or the single-best ball.
    var avgTopHalfExitVelocity: Double? {
        guard !swings.isEmpty else { return nil }
        let sorted = swings.map(\.exitVelocityMPH).sorted(by: >)
        let half = Array(sorted.prefix(max(1, sorted.count / 2)))
        return average(half)
    }

    func share(of type: BattedBallType) -> Double {
        guard !swings.isEmpty else { return 0 }
        return Double(swings.filter { $0.battedBallType == type }.count) / Double(count)
    }

    func share(of third: FieldThird) -> Double {
        guard !swings.isEmpty else { return 0 }
        return Double(swings.filter { $0.field == third }.count) / Double(count)
    }

    /// Pull / center / oppo, resolved for the hitter's handedness so "pull" is
    /// meaningful rather than just "left field".
    func spraySplit(for handedness: Handedness) -> (pull: Double, center: Double, oppo: Double) {
        (share(of: handedness.pullSide), share(of: .center), share(of: handedness.oppositeSide))
    }

    private func average(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        return values.reduce(0, +) / Double(values.count)
    }
}
