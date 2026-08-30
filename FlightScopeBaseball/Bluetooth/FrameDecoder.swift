import Foundation

/// Applies a `FrameDecoderSpec` to raw notification bytes.
///
/// Everything here is total: malformed frames return `nil` rather than
/// throwing or trapping. Bytes arriving from a radio are never trusted, and a
/// half-written offset in the config screen must not be able to crash a session.
struct FrameDecoder {
    let spec: FrameDecoderSpec

    func decode(_ data: Data) -> LaunchMonitorReading? {
        guard matchesFrameFilter(data) else { return nil }

        let reading: LaunchMonitorReading?
        switch spec.mode {
        case .unconfigured: reading = nil
        case .json:   reading = decodeJSON(data)
        case .text:   reading = decodeText(data)
        case .binary: reading = decodeBinary(data)
        }
        guard var reading else { return nil }
        applyUnitScales(to: &reading)
        return reading.hasBallSpeed ? reading : nil
    }

    // MARK: - Filtering

    private func matchesFrameFilter(_ data: Data) -> Bool {
        if spec.expectedLength > 0, data.count != spec.expectedLength { return false }
        let header = Data(hex: spec.frameHeaderHex)
        if !header.isEmpty {
            guard data.count >= header.count, data.prefix(header.count) == header else {
                return false
            }
        }
        return true
    }

    // MARK: - Strategies

    private func decodeJSON(_ data: Data) -> LaunchMonitorReading? {
        guard let object = try? JSONSerialization.jsonObject(with: data),
              let dictionary = flatten(object) else { return nil }
        var reading = LaunchMonitorReading()
        for (key, value) in dictionary {
            if let metric = matchKey(key) {
                assign(value, to: metric, in: &reading)
            } else {
                reading.extras[key] = value
            }
        }
        return reading
    }

    /// Accepts `key=value` and `key:value`, separated by commas, semicolons or
    /// newlines — the shapes text-mode telemetry actually shows up in.
    private func decodeText(_ data: Data) -> LaunchMonitorReading? {
        guard let string = String(data: data, encoding: .utf8) else { return nil }
        var reading = LaunchMonitorReading()
        var matched = false
        let separators = CharacterSet(charactersIn: ",;\n\r\t")
        for token in string.components(separatedBy: separators) {
            let parts = token.split(whereSeparator: { $0 == "=" || $0 == ":" })
            guard parts.count == 2,
                  let value = Double(parts[1].trimmingCharacters(in: .whitespaces))
            else { continue }
            let key = parts[0].trimmingCharacters(in: .whitespaces)
            if let metric = matchKey(key) {
                assign(value, to: metric, in: &reading)
                matched = true
            } else {
                reading.extras[key] = value
            }
        }
        return matched ? reading : nil
    }

    private func decodeBinary(_ data: Data) -> LaunchMonitorReading? {
        var reading = LaunchMonitorReading()
        var matched = false
        for field in spec.fields {
            guard let raw = data.number(at: field.byteOffset, as: field.type) else { continue }
            assign(raw * field.scale + field.offset, to: field.metric, in: &reading)
            matched = true
        }
        return matched ? reading : nil
    }

    // MARK: - Helpers

    /// Key matching is case- and punctuation-insensitive, because device JSON
    /// uses every convention under the sun (`ballSpeed`, `ball_speed`, `BallSpd`).
    private func matchKey(_ key: String) -> MetricKey? {
        if let exact = spec.keyMap[key] { return exact }
        let normalized = Self.normalize(key)
        for (candidate, metric) in spec.keyMap where Self.normalize(candidate) == normalized {
            return metric
        }
        return nil
    }

    static func normalize(_ key: String) -> String {
        key.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    private func assign(_ value: Double, to metric: MetricKey, in reading: inout LaunchMonitorReading) {
        guard value.isFinite else { return }
        switch metric {
        case .ballSpeed:        reading.ballSpeedMPH = value
        case .verticalLaunch:   reading.verticalLaunchDeg = value
        case .horizontalLaunch: reading.horizontalLaunchDeg = value
        case .spinRate:         reading.spinRateRPM = value
        case .spinAxis:         reading.spinAxisDeg = value
        case .clubSpeed:        reading.clubSpeedMPH = value
        case .carry:            reading.deviceCarryYards = value
        }
    }

    private func applyUnitScales(to reading: inout LaunchMonitorReading) {
        for (metric, scale) in spec.unitScale where scale != 1 && scale != 0 {
            switch metric {
            case .ballSpeed:        reading.ballSpeedMPH.map { reading.ballSpeedMPH = $0 * scale }
            case .verticalLaunch:   reading.verticalLaunchDeg.map { reading.verticalLaunchDeg = $0 * scale }
            case .horizontalLaunch: reading.horizontalLaunchDeg.map { reading.horizontalLaunchDeg = $0 * scale }
            case .spinRate:         reading.spinRateRPM.map { reading.spinRateRPM = $0 * scale }
            case .spinAxis:         reading.spinAxisDeg.map { reading.spinAxisDeg = $0 * scale }
            case .clubSpeed:        reading.clubSpeedMPH.map { reading.clubSpeedMPH = $0 * scale }
            case .carry:            reading.deviceCarryYards.map { reading.deviceCarryYards = $0 * scale }
            }
        }
    }

    /// Flattens nested JSON to dotted keys so `{"shot":{"ballSpeed":92}}` can be
    /// mapped as either `ballSpeed` or `shot.ballSpeed`.
    private func flatten(_ object: Any, prefix: String = "") -> [String: Double]? {
        guard let dictionary = object as? [String: Any] else { return nil }
        var result: [String: Double] = [:]
        for (key, value) in dictionary {
            let path = prefix.isEmpty ? key : "\(prefix).\(key)"
            if let number = value as? NSNumber {
                result[path] = number.doubleValue
                result[key] = number.doubleValue
            } else if let string = value as? String, let number = Double(string) {
                result[path] = number
                result[key] = number
            } else if let nested = flatten(value, prefix: path) {
                result.merge(nested) { current, _ in current }
            }
        }
        return result
    }
}

// MARK: - Byte reading

extension Data {
    init(hex: String) {
        let cleaned = hex.filter(\.isHexDigit)
        var bytes: [UInt8] = []
        var index = cleaned.startIndex
        while index < cleaned.endIndex,
              let next = cleaned.index(index, offsetBy: 2, limitedBy: cleaned.endIndex) {
            guard let byte = UInt8(cleaned[index..<next], radix: 16) else { break }
            bytes.append(byte)
            index = next
        }
        self = Data(bytes)
    }

    var hexString: String {
        map { String(format: "%02X", $0) }.joined(separator: " ")
    }

    /// Bounds-checked, alignment-safe read of a fixed-width number.
    func number(at offset: Int, as type: NumericType) -> Double? {
        let width = type.byteWidth
        guard offset >= 0, offset + width <= count else { return nil }
        let bytes = [UInt8](self[(startIndex + offset)..<(startIndex + offset + width)])

        func assemble(littleEndian: Bool) -> UInt32 {
            let ordered = littleEndian ? bytes.reversed().map { $0 } : bytes
            return ordered.reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        }

        switch type {
        case .uint8:  return Double(bytes[0])
        case .int8:   return Double(Int8(bitPattern: bytes[0]))
        case .uint16le: return Double(UInt16(truncatingIfNeeded: assemble(littleEndian: true)))
        case .uint16be: return Double(UInt16(truncatingIfNeeded: assemble(littleEndian: false)))
        case .int16le:  return Double(Int16(bitPattern: UInt16(truncatingIfNeeded: assemble(littleEndian: true))))
        case .int16be:  return Double(Int16(bitPattern: UInt16(truncatingIfNeeded: assemble(littleEndian: false))))
        case .uint32le: return Double(assemble(littleEndian: true))
        case .uint32be: return Double(assemble(littleEndian: false))
        case .int32le:  return Double(Int32(bitPattern: assemble(littleEndian: true)))
        case .int32be:  return Double(Int32(bitPattern: assemble(littleEndian: false)))
        case .float32le: return Double(Float(bitPattern: assemble(littleEndian: true)))
        case .float32be: return Double(Float(bitPattern: assemble(littleEndian: false)))
        }
    }
}
