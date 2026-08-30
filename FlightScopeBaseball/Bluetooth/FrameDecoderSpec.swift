import Foundation

/// Which launch-monitor metric a decoded number represents.
enum MetricKey: String, Codable, CaseIterable, Identifiable {
    case ballSpeed        = "Ball Speed"
    case verticalLaunch   = "Vertical Launch"
    case horizontalLaunch = "Horizontal Launch"
    case spinRate         = "Spin Rate"
    case spinAxis         = "Spin Axis"
    case clubSpeed        = "Club / Bat Speed"
    case carry            = "Carry (device)"
    var id: String { rawValue }

    var baseballName: String {
        switch self {
        case .ballSpeed:        "Exit Velocity"
        case .verticalLaunch:   "Launch Angle"
        case .horizontalLaunch: "Spray Angle"
        case .spinRate:         "Spin Rate"
        case .spinAxis:         "Spin Axis"
        case .clubSpeed:        "Bat Speed"
        case .carry:            "Device Carry"
        }
    }
}

/// How to pull a number out of a byte buffer.
enum NumericType: String, Codable, CaseIterable, Identifiable {
    case uint8, int8
    case uint16le, uint16be, int16le, int16be
    case uint32le, uint32be, int32le, int32be
    case float32le, float32be
    var id: String { rawValue }

    var byteWidth: Int {
        switch self {
        case .uint8, .int8: 1
        case .uint16le, .uint16be, .int16le, .int16be: 2
        default: 4
        }
    }
}

/// One field inside a binary frame.
struct BinaryFieldSpec: Codable, Hashable, Identifiable {
    var id: UUID = UUID()
    var metric: MetricKey
    var byteOffset: Int
    var type: NumericType
    /// Raw value is multiplied by this. Devices commonly send tenths or
    /// hundredths as integers, so 0.1 and 0.01 are the usual answers.
    var scale: Double = 1
    /// Added after scaling, for fields stored with a bias.
    var offset: Double = 0
}

/// How to read a notification payload. Three strategies cover essentially every
/// launch monitor: line-oriented text, JSON, or a packed binary struct.
struct FrameDecoderSpec: Codable, Hashable {
    enum Mode: String, Codable, CaseIterable, Identifiable {
        case unconfigured = "Not configured"
        case json   = "JSON"
        case text   = "Text key=value"
        case binary = "Binary fields"
        var id: String { rawValue }
    }

    var mode: Mode = .unconfigured

    /// Only decode frames starting with these bytes (hex). Blank accepts all.
    /// Most devices multiplex several message types on one characteristic, so
    /// this is how you pick out the shot frame.
    var frameHeaderHex: String = ""
    /// Only decode frames of exactly this length. Zero accepts all.
    var expectedLength: Int = 0

    /// For `.json` and `.text`: which incoming key maps to which metric.
    var keyMap: [String: MetricKey] = [:]
    /// For `.binary`.
    var fields: [BinaryFieldSpec] = []

    /// Applied to every value after decoding, per metric. Lets you fix a
    /// units mismatch (m/s to mph) without redoing the field layout.
    var unitScale: [MetricKey: Double] = [:]
}
