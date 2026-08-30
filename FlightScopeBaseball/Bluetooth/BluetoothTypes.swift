import Foundation
import CoreBluetooth

enum ConnectionState: Equatable {
    case unknown
    case unsupported
    case unauthorized
    case poweredOff
    case idle
    case scanning
    case connecting(String)
    case connected(String)
    case failed(String)

    var isConnected: Bool { if case .connected = self { return true }; return false }

    var label: String {
        switch self {
        case .unknown:            "Starting up…"
        case .unsupported:        "Bluetooth unavailable"
        case .unauthorized:       "Bluetooth permission denied"
        case .poweredOff:         "Bluetooth is off"
        case .idle:               "Not connected"
        case .scanning:           "Scanning…"
        case .connecting(let n):  "Connecting to \(n)…"
        case .connected(let n):   "Connected to \(n)"
        case .failed(let reason): "Error: \(reason)"
        }
    }

    var systemImage: String {
        switch self {
        case .connected:                        "antenna.radiowaves.left.and.right"
        case .scanning, .connecting:            "dot.radiowaves.left.and.right"
        case .failed, .unsupported, .unauthorized, .poweredOff: "exclamationmark.triangle.fill"
        default:                                "antenna.radiowaves.left.and.right.slash"
        }
    }
}

/// A peripheral seen during a scan.
struct DiscoveredDevice: Identifiable, Hashable {
    let id: UUID
    var name: String
    var rssi: Int
    var advertisedServices: [String]
    var isLikelyMevo: Bool
}

/// One notification frame, captured for analysis.
struct CapturedFrame: Identifiable, Hashable {
    let id = UUID()
    let timestamp: Date
    let serviceUUID: String
    let characteristicUUID: String
    let data: Data

    var hex: String { data.hexString }
    /// Printable rendering when the payload happens to be text, which is the
    /// first thing worth checking on an unknown protocol.
    var asciiPreview: String? {
        guard let text = String(data: data, encoding: .utf8),
              text.unicodeScalars.allSatisfy({ $0.value >= 9 && $0.value < 127 }),
              text.contains(where: { $0.isLetter || $0.isNumber })
        else { return nil }
        return text
    }
}

/// A characteristic we found and what we can do with it.
struct DiscoveredCharacteristic: Identifiable, Hashable {
    var id: String { "\(serviceUUID)/\(uuid)" }
    let serviceUUID: String
    let uuid: String
    let canNotify: Bool
    let canWrite: Bool
    let canRead: Bool
    var isSubscribed: Bool = false

    var propertySummary: String {
        var parts: [String] = []
        if canRead { parts.append("read") }
        if canWrite { parts.append("write") }
        if canNotify { parts.append("notify") }
        return parts.isEmpty ? "—" : parts.joined(separator: ", ")
    }
}
