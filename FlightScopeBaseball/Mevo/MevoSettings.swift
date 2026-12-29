import Foundation

/// How the unit is set up, sent to it on every connection.
struct MevoSettings: Codable, Hashable {
    enum Space: String, Codable, CaseIterable, Identifiable {
        /// The ball is stopped by a net or cage a short way out.
        case net = "Net or cage"
        /// The unit can follow the ball for its whole flight.
        case openField = "Open field"
        var id: String { rawValue }
        var detectionMode: UInt8 { self == .net ? 9 : 8 }
    }

    var space: Space = .net
    /// Unit to ball, feet.
    var distanceToBallFeet: Double = 8
    /// How far the surface under the ball sits above the unit, inches. Zero
    /// means the ball is level with the Mevo+.
    var surfaceHeightInches: Double = 0

    var rangeMM: Int { min(max(Int((distanceToBallFeet * 304.8).rounded()), 0), 32_000) }
    /// One byte on the wire, so about 10 inches is the most the unit takes.
    var surfaceHeightMM: UInt8 { UInt8(min(max((surfaceHeightInches * 25.4).rounded(), 0), 255)) }
    /// A baseball's centre is 1.45 in above whatever it rests on, which is
    /// what golf's usual 1.5 in tee setting describes.
    static let ballCentreHeightMetres = 0.0381
}
