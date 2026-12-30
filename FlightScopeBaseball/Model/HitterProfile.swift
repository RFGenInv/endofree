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
    var level: HitterLevel = .eightAndUnder

    /// Degrees to add to the device's horizontal launch to line it up with
    /// center field. The Mevo+ defines "straight" as its own aim line, so if
    /// the unit sits behind the plate slightly off-axis, every ball reads
    /// pulled. Set in Setup, Aim Calibration.
    var sprayOffsetDeg: Double = 0

    /// Some setups have the unit behind the hitter facing out; others are
    /// mirrored. Flips the sign of the horizontal launch.
    var mirrorSpray: Bool = false

    /// The device often can't measure a baseball's spin. When it can't, we assume this much backspin so carry is still estimated
    /// rather than left blank. 2000–2500 rpm is typical for a well-struck ball.
    /// This is the figure at 90 mph; slower hits are given less in proportion.
    var assumedBackspinRPM: Double = 2200

    func assumedBackspin(atExitVelocity mph: Double) -> Double {
        assumedBackspinRPM * min(1, max(0, mph) / 90)
    }

    /// How the Mevo+ is set up.
    var mevo = MevoSettings()

    var atmosphere: Atmosphere = .standard
    var fieldPreset: FieldDimensions.Preset = .littleLeague
    var customField: FieldDimensions = .mlbAverage

    var field: FieldDimensions {
        fieldPreset.dimensions ?? customField
    }
}
