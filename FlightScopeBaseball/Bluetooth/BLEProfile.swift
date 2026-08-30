import Foundation
import CoreBluetooth

/// Which Bluetooth service and characteristics to talk to, and how to read the
/// bytes that come back.
///
/// This is deliberately *data*, not code. FlightScope publishes no third-party
/// SDK for the Mevo+, so the real UUIDs and frame layout have to be discovered
/// from the device itself (see `CaptureLabView`). Keeping the profile editable
/// at runtime means going from "captured a frame" to "app reads my shots" is a
/// text field, not a new build.
struct BLEProfile: Codable, Hashable, Identifiable {
    var id: UUID = UUID()
    var name: String

    /// Advertised name prefix used to spot the unit while scanning.
    var namePrefixes: [String] = ["Mevo", "FS", "FlightScope"]
    /// Service UUIDs to filter the scan by. Empty means "scan for everything",
    /// which is what you want before you know the answer.
    var serviceUUIDs: [String] = []
    /// Characteristic that pushes shot data. Empty means "subscribe to every
    /// notifying characteristic you find" — the discovery default.
    var notifyCharacteristicUUID: String?
    /// Characteristic used to send commands (mode changes, keep-alives).
    var writeCharacteristicUUID: String?
    /// Bytes to write once connected, hex, to put the unit into streaming mode.
    var handshakeHex: String?

    var decoder: FrameDecoderSpec = .init()

    var cbServiceUUIDs: [CBUUID]? {
        let ids = serviceUUIDs.compactMap { CBUUID(safe: $0) }
        return ids.isEmpty ? nil : ids
    }

    /// The profile the app ships with: no filters, subscribe to everything,
    /// decode nothing. It exists to *find* the answer, not to assume one.
    static let discovery = BLEProfile(
        name: "Discovery (subscribe to everything)",
        namePrefixes: ["Mevo", "FS", "FlightScope"],
        serviceUUIDs: [],
        notifyCharacteristicUUID: nil,
        writeCharacteristicUUID: nil,
        handshakeHex: nil,
        decoder: FrameDecoderSpec()
    )
}

extension CBUUID {
    /// `CBUUID(string:)` traps on malformed input, which is unacceptable for a
    /// value the user typed into a text field.
    convenience init?(safe string: String) {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let hex = trimmed.replacingOccurrences(of: "-", with: "")
        let validLengths = [4, 8, 32]
        guard validLengths.contains(hex.count),
              hex.allSatisfy({ $0.isHexDigit }) else { return nil }
        self.init(string: trimmed)
    }
}
