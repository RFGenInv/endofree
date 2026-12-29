import Foundation

/// Outfield shape, in feet from home plate. Interpolated between the five
/// distances every ballpark quotes, so a custom field only needs those.
struct FieldDimensions: Codable, Hashable {
    var leftFieldLine: Double = 330
    var leftCenter: Double = 375
    var centerField: Double = 400
    var rightCenter: Double = 375
    var rightFieldLine: Double = 330
    var fenceHeightFeet: Double = 8

    /// Infield reference distances used for drawing.
    var basePathFeet: Double = 90
    var moundDistanceFeet: Double = 60.5

    static let mlbAverage = FieldDimensions()

    static let littleLeague = FieldDimensions(
        leftFieldLine: 200, leftCenter: 200, centerField: 200,
        rightCenter: 200, rightFieldLine: 200, fenceHeightFeet: 4,
        basePathFeet: 60, moundDistanceFeet: 46
    )

    static let highSchool = FieldDimensions(
        leftFieldLine: 320, leftCenter: 355, centerField: 385,
        rightCenter: 355, rightFieldLine: 320, fenceHeightFeet: 8
    )

    static let college = FieldDimensions(
        leftFieldLine: 330, leftCenter: 370, centerField: 400,
        rightCenter: 370, rightFieldLine: 330, fenceHeightFeet: 8
    )

    /// Fence distance at a given spray angle, °, negative toward left field.
    /// Piecewise-linear across line / gap / center, which is how parks are
    /// actually specified and close enough for a landing chart.
    func fenceDistance(atSprayAngle angle: Double) -> Double {
        let a = max(-45, min(45, angle))
        // -45° = left line, -22.5° = left-center, 0° = center, etc.
        switch a {
        case ..<(-22.5):
            return interpolate(a, -45, -22.5, leftFieldLine, leftCenter)
        case ..<0:
            return interpolate(a, -22.5, 0, leftCenter, centerField)
        case ..<22.5:
            return interpolate(a, 0, 22.5, centerField, rightCenter)
        default:
            return interpolate(a, 22.5, 45, rightCenter, rightFieldLine)
        }
    }

    private func interpolate(_ x: Double, _ x0: Double, _ x1: Double,
                             _ y0: Double, _ y1: Double) -> Double {
        guard x1 - x0 != 0 else { return y0 }
        let t = (x - x0) / (x1 - x0)
        return y0 + (y1 - y0) * t
    }

    var maxDistance: Double {
        max(leftFieldLine, max(leftCenter, max(centerField, max(rightCenter, rightFieldLine))))
    }

    enum Preset: String, Codable, CaseIterable, Identifiable {
        case littleLeague = "Little League"
        case highSchool = "High School"
        case college = "College"
        case mlb = "MLB Average"
        case custom = "Custom"

        var id: String { rawValue }

        var dimensions: FieldDimensions? {
            switch self {
            case .littleLeague: .littleLeague
            case .highSchool:   .highSchool
            case .college:      .college
            case .mlb:          .mlbAverage
            case .custom:       nil
            }
        }
    }
}
