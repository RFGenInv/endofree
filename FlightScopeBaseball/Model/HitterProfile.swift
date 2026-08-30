import Foundation

enum Handedness: String, Codable, CaseIterable, Identifiable {
    case right = "Right", left = "Left"
    var id: String { rawValue }

    /// The field a pulled ball goes to.
    var pullSide: FieldThird { self == .right ? .left : .right }
    var oppositeSide: FieldThird { self == .right ? .right : .left }
}

/// Everything about *this* hitter and *this* setup that the app needs in order
/// to read a raw device frame as a baseball swing.
struct HitterProfile: Codable, Hashable {
    var name: String = "Hitter"
    var handedness: Handedness = .right

    /// Degrees to add to the device's horizontal launch to line it up with
    /// center field. The Mevo+ defines "straight" as its own aim line, so if
    /// the unit sits behind the plate slightly off-axis, every ball reads
    /// pulled. The Aim Calibration screen sets this from a known-straight ball.
    var sprayOffsetDeg: Double = 0

    /// Some setups have the unit behind the hitter facing out; others are
    /// mirrored. Flips the sign of the horizontal launch.
    var mirrorSpray: Bool = false

    /// The device reports spin only when it can see the metallic sticker. When
    /// it can't, we assume this much backspin so carry is still estimated
    /// rather than left blank. 2000–2500 rpm is typical for a well-struck ball.
    var assumedBackspinRPM: Double = 2200

    var atmosphere: Atmosphere = .standard
    var fieldPreset: FieldDimensions.Preset = .mlb
    var customField: FieldDimensions = .mlbAverage

    var field: FieldDimensions {
        fieldPreset.dimensions ?? customField
    }
}
