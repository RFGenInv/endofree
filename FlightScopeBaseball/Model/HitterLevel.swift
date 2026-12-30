import Foundation

/// What counts as a good hit depends on who is hitting. The speeds are
/// goals drawn from published exit-velocity-by-age charts, which disagree by
/// 5 to 10 mph, so they are round numbers rather than precise ones.
enum HitterLevel: String, Codable, CaseIterable, Identifiable {
    case eightAndUnder = "8 and under"
    case nineToTwelve = "9 to 12"
    case teen = "13 to 18"
    case adult = "College and up"
    var id: String { rawValue }

    /// Exit velocity that is hard contact for this level, mph.
    var hardHitMPH: Double {
        switch self {
        case .eightAndUnder: 50
        case .nineToTwelve:  65
        case .teen:          85
        case .adult:         95
        }
    }

    var usualField: FieldDimensions.Preset {
        switch self {
        case .eightAndUnder, .nineToTwelve: .littleLeague
        case .teen:                         .highSchool
        case .adult:                        .college
        }
    }

    func isHardHit(_ swing: BaseballSwing) -> Bool { swing.exitVelocityMPH >= hardHitMPH }

    /// Launch angles where hard contact usually becomes a hit.
    static let goodLaunch = 10.0...30.0

    /// Hit hard and at a good angle.
    func isGreatHit(_ swing: BaseballSwing) -> Bool {
        isHardHit(swing) && Self.goodLaunch.contains(swing.launchAngleDeg)
    }
}
