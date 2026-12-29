import Foundation

// The Mevo+ wire format: framing, byte stuffing, checksum and number codecs.
//
// FlightScope publishes no specification. The protocol knowledge in this
// folder is ported from ironsight (https://github.com/divotmaker/ironsight),
// Copyright (c) 2026 Eric Thill, used under the MIT licence. See
// THIRD_PARTY_NOTICES.md.

/// The processors inside the unit that messages are addressed to.
enum MevoBus: UInt8 {
    case app = 0x10
    case camera = 0x12
    case avr = 0x30
    case dsp = 0x40
}

/// One message: `F0 [stuffed: dest src type payload checksum] F1`.
struct MevoFrame: Equatable {
    var dest: MevoBus
    var src: MevoBus
    var type: UInt8
    var payload: [UInt8]

    private static let start: UInt8 = 0xF0
    private static let end: UInt8 = 0xF1
    private static let escape: UInt8 = 0xFD

    init(dest: MevoBus, src: MevoBus = .app, type: UInt8, payload: [UInt8] = []) {
        self.dest = dest
        self.src = src
        self.type = type
        self.payload = payload
    }

    /// Parses one complete wire frame. Returns nil for anything malformed:
    /// bytes off a radio link are never trusted.
    init?(wire: [UInt8]) {
        guard wire.count >= 7, wire.first == Self.start, wire.last == Self.end else { return nil }
        let interior = Array(wire[1..<(wire.count - 1)])

        // Remember where each decoded byte came from: the checksum covers the
        // stuffed bytes, not the decoded ones.
        var decoded: [(byte: UInt8, wireOffset: Int)] = []
        var index = 0
        while index < interior.count {
            if interior[index] == Self.escape {
                guard index + 1 < interior.count else { return nil }
                let original: UInt8
                switch interior[index + 1] {
                case 0x01: original = 0xF0
                case 0x02: original = 0xF1
                case 0x03: original = 0xFD
                case 0x04: original = 0xFA
                default: return nil
                }
                decoded.append((original, index))
                index += 2
            } else {
                decoded.append((interior[index], index))
                index += 1
            }
        }
        guard decoded.count >= 5 else { return nil }

        let checksumStart = decoded.count - 2
        let received = UInt16(decoded[checksumStart].byte) << 8 | UInt16(decoded[checksumStart + 1].byte)
        guard received == Self.checksum(interior[..<decoded[checksumStart].wireOffset]),
              let dest = MevoBus(rawValue: decoded[0].byte),
              let src = MevoBus(rawValue: decoded[1].byte)
        else { return nil }

        self.dest = dest
        self.src = src
        type = decoded[2].byte
        payload = decoded[3..<checksumStart].map(\.byte)
    }

    func encoded() -> [UInt8] {
        let body = Self.stuff([dest.rawValue, src.rawValue, type] + payload)
        let sum = Self.checksum(body[...])
        return [Self.start] + body + Self.stuff([UInt8(sum >> 8), UInt8(sum & 0xFF)]) + [Self.end]
    }

    private static func checksum(_ bytes: ArraySlice<UInt8>) -> UInt16 {
        bytes.reduce(0) { $0 &+ UInt16($1) }
    }

    private static func stuff(_ bytes: [UInt8]) -> [UInt8] {
        bytes.flatMap { byte -> [UInt8] in
            switch byte {
            case 0xF0: [escape, 0x01]
            case 0xF1: [escape, 0x02]
            case 0xFD: [escape, 0x03]
            case 0xFA: [escape, 0x04]
            default:   [byte]
            }
        }
    }
}

/// Cuts a TCP byte stream into frames, holding partial ones between reads.
struct MevoFrameSplitter {
    private var buffer: [UInt8] = []
    /// No real frame comes close to this; it stops a stream that never sends
    /// an end marker from growing the buffer without limit.
    private let maxBuffered = 65_536

    mutating func feed(_ bytes: [UInt8]) -> [[UInt8]] {
        buffer += bytes
        var frames: [[UInt8]] = []
        while let start = buffer.firstIndex(of: 0xF0) {
            guard let end = buffer[(start + 1)...].firstIndex(of: 0xF1) else {
                buffer.removeFirst(start)
                if buffer.count > maxBuffered { buffer.removeAll() }
                return frames
            }
            frames.append(Array(buffer[start...end]))
            buffer.removeFirst(end + 1)
        }
        buffer.removeAll()
        return frames
    }
}

// MARK: - Numbers (all big-endian)

extension Array where Element == UInt8 {
    func int16(at offset: Int) -> Int? {
        guard offset >= 0, offset + 2 <= count else { return nil }
        return Int(Int16(bitPattern: UInt16(self[offset]) << 8 | UInt16(self[offset + 1])))
    }

    func int24(at offset: Int) -> Int? {
        guard offset >= 0, offset + 3 <= count else { return nil }
        let raw = Int(self[offset]) << 16 | Int(self[offset + 1]) << 8 | Int(self[offset + 2])
        return raw >= 0x80_0000 ? raw - 0x100_0000 : raw
    }

    /// FlightScope's 5-byte float: signed 16-bit exponent, signed 24-bit
    /// mantissa, value = mantissa * 2^(exponent - 23).
    func float40(at offset: Int) -> Double? {
        guard let exponent = int16(at: offset), let mantissa = int24(at: offset + 2) else { return nil }
        return Double(mantissa) * pow(2, Double(exponent - 23))
    }

    static func int16(_ value: Int) -> [UInt8] {
        let raw = UInt16(bitPattern: Int16(clamping: value))
        return [UInt8(raw >> 8), UInt8(raw & 0xFF)]
    }

    static func int24(_ value: Int) -> [UInt8] {
        let raw = UInt32(bitPattern: Int32(truncatingIfNeeded: value))
        return [UInt8(raw >> 16 & 0xFF), UInt8(raw >> 8 & 0xFF), UInt8(raw & 0xFF)]
    }

    static func float40(_ value: Double) -> [UInt8] {
        guard value != 0, value.isFinite else { return [0, 0, 0, 0, 0] }
        // Normalise the fraction to [0.5, 1), as C's frexp does.
        let exponent = Int(value.exponent) + 1
        let mantissa = Int((abs(value) * pow(2, Double(23 - exponent))).rounded(.down))
        return int16(exponent) + int24(value < 0 ? -mantissa : mantissa)
    }
}
