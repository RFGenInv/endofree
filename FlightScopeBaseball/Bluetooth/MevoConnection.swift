import Foundation
import CoreBluetooth
import Combine

/// Owns the CoreBluetooth central and turns notification frames into readings.
///
/// Two responsibilities that would normally be split, but which are the same
/// job here: in *discovery* mode it subscribes to every notifying
/// characteristic and records what arrives; once a `BLEProfile` has a working
/// decoder, the same pipeline starts emitting `LaunchMonitorReading`s.
@MainActor
final class MevoConnection: NSObject, ObservableObject {

    @Published private(set) var state: ConnectionState = .unknown
    @Published private(set) var discoveredDevices: [DiscoveredDevice] = []
    @Published private(set) var characteristics: [DiscoveredCharacteristic] = []
    @Published private(set) var frames: [CapturedFrame] = []
    @Published private(set) var lastFrameAt: Date?
    @Published var isCapturing = true
    @Published var profile: BLEProfile

    /// Emits once per successfully decoded shot.
    let readings = PassthroughSubject<LaunchMonitorReading, Never>()

    /// Frames are kept in memory for the capture lab; cap it so a long session
    /// with a chatty device can't grow without bound.
    private let maxFrames = 2_000

    private var central: CBCentralManager!
    private var peripheral: CBPeripheral?
    /// Peripherals seen during the current scan, retained by identifier.
    /// `retrievePeripherals(withIdentifiers:)` is not reliable for a peripheral
    /// that has only ever been advertised at us, so hold the object itself —
    /// CoreBluetooth also drops any peripheral we do not keep a strong
    /// reference to, which silently breaks the connect call.
    private var knownPeripherals: [UUID: CBPeripheral] = [:]
    private var writeCharacteristic: CBCharacteristic?
    private var scanTimer: Timer?

    init(profile: BLEProfile = .discovery) {
        self.profile = profile
        super.init()
        central = CBCentralManager(delegate: self, queue: .main)
    }

    // MARK: - Scanning

    func startScan() {
        guard central.state == .poweredOn else {
            state = mapCentralState(central.state)
            return
        }
        discoveredDevices.removeAll()
        knownPeripherals.removeAll()
        state = .scanning
        // `allowDuplicates` keeps RSSI live so the user can tell which unit is
        // theirs by walking toward it.
        central.scanForPeripherals(
            withServices: profile.cbServiceUUIDs,
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: true]
        )
        scanTimer?.invalidate()
        scanTimer = Timer.scheduledTimer(withTimeInterval: 20, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.stopScan() }
        }
    }

    func stopScan() {
        scanTimer?.invalidate()
        scanTimer = nil
        central.stopScan()
        if case .scanning = state { state = .idle }
    }

    // MARK: - Connecting

    func connect(to device: DiscoveredDevice) {
        guard let target = knownPeripherals[device.id]
            ?? central.retrievePeripherals(withIdentifiers: [device.id]).first else {
            state = .failed("Device no longer available")
            return
        }
        stopScan()
        characteristics.removeAll()
        peripheral = target
        target.delegate = self
        state = .connecting(device.name)
        central.connect(target)
    }

    func disconnect() {
        if let peripheral { central.cancelPeripheralConnection(peripheral) }
        peripheral = nil
        writeCharacteristic = nil
        characteristics.removeAll()
        state = .idle
    }

    // MARK: - Capture lab actions

    func clearFrames() {
        frames.removeAll()
        lastFrameAt = nil
    }

    func setSubscription(_ subscribed: Bool, for target: DiscoveredCharacteristic) {
        guard let peripheral,
              let service = peripheral.services?.first(where: { $0.uuid.uuidString == target.serviceUUID }),
              let characteristic = service.characteristics?.first(where: { $0.uuid.uuidString == target.uuid })
        else { return }
        peripheral.setNotifyValue(subscribed, for: characteristic)
    }

    /// Sends arbitrary bytes to the configured write characteristic. Needed
    /// because some units stay silent until they are told to stream.
    func send(hex: String) {
        guard let peripheral, let characteristic = writeCharacteristic else { return }
        let data = Data(hex: hex)
        guard !data.isEmpty else { return }
        let type: CBCharacteristicWriteType =
            characteristic.properties.contains(.write) ? .withResponse : .withoutResponse
        peripheral.writeValue(data, for: characteristic, type: type)
    }

    /// Re-runs the current decoder over everything already captured. Lets the
    /// user tweak an offset and immediately see whether it produces sane
    /// numbers, without swinging again.
    func replayCapturedFrames() -> [LaunchMonitorReading] {
        let decoder = FrameDecoder(spec: profile.decoder)
        return frames.compactMap { decoder.decode($0.data) }
    }

    func exportCaptureJSON() -> Data? {
        let payload = frames.map { frame in
            [
                "timestamp": ISO8601DateFormatter().string(from: frame.timestamp),
                "service": frame.serviceUUID,
                "characteristic": frame.characteristicUUID,
                "length": frame.data.count,
                "hex": frame.data.hexString.replacingOccurrences(of: " ", with: ""),
                "ascii": frame.asciiPreview ?? ""
            ] as [String: Any]
        }
        return try? JSONSerialization.data(
            withJSONObject: ["device": profile.name, "frames": payload],
            options: [.prettyPrinted, .sortedKeys]
        )
    }

    // MARK: - Internals

    private func mapCentralState(_ state: CBManagerState) -> ConnectionState {
        switch state {
        case .poweredOn:    .idle
        case .poweredOff:   .poweredOff
        case .unauthorized: .unauthorized
        case .unsupported:  .unsupported
        default:            .unknown
        }
    }

    fileprivate func ingest(_ frame: CapturedFrame) {
        lastFrameAt = frame.timestamp
        if isCapturing {
            frames.append(frame)
            if frames.count > maxFrames { frames.removeFirst(frames.count - maxFrames) }
        }
        if let reading = FrameDecoder(spec: profile.decoder).decode(frame.data) {
            readings.send(reading)
        }
    }
}

// MARK: - CBCentralManagerDelegate

extension MevoConnection: CBCentralManagerDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        let snapshot = central.state
        Task { @MainActor in
            self.state = self.mapCentralState(snapshot)
            if snapshot == .poweredOn { self.startScan() }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager,
                                    didDiscover peripheral: CBPeripheral,
                                    advertisementData: [String: Any],
                                    rssi RSSI: NSNumber) {
        let advertisedName = advertisementData[CBAdvertisementDataLocalNameKey] as? String
        let name = advertisedName ?? peripheral.name ?? "Unnamed device"
        let services = (advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID])?
            .map(\.uuidString) ?? []
        let identifier = peripheral.identifier
        let discovered = peripheral

        Task { @MainActor in
            self.knownPeripherals[identifier] = discovered
            let looksRight = self.profile.namePrefixes.contains {
                name.range(of: $0, options: .caseInsensitive) != nil
            }
            let device = DiscoveredDevice(
                id: identifier, name: name, rssi: RSSI.intValue,
                advertisedServices: services, isLikelyMevo: looksRight
            )
            if let index = self.discoveredDevices.firstIndex(where: { $0.id == identifier }) {
                self.discoveredDevices[index] = device
            } else {
                self.discoveredDevices.append(device)
            }
            // Best candidates first: likely Mevo units, then by signal strength.
            self.discoveredDevices.sort {
                $0.isLikelyMevo != $1.isLikelyMevo ? $0.isLikelyMevo : $0.rssi > $1.rssi
            }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        let name = peripheral.name ?? "Device"
        peripheral.discoverServices(nil)
        Task { @MainActor in self.state = .connected(name) }
    }

    nonisolated func centralManager(_ central: CBCentralManager,
                                    didFailToConnect peripheral: CBPeripheral, error: Error?) {
        let message = error?.localizedDescription ?? "Could not connect"
        Task { @MainActor in self.state = .failed(message) }
    }

    nonisolated func centralManager(_ central: CBCentralManager,
                                    didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        Task { @MainActor in
            self.characteristics.removeAll()
            self.writeCharacteristic = nil
            self.state = error.map { .failed("Disconnected: \($0.localizedDescription)") } ?? .idle
        }
    }
}

// MARK: - CBPeripheralDelegate

extension MevoConnection: CBPeripheralDelegate {
    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        for service in peripheral.services ?? [] {
            peripheral.discoverCharacteristics(nil, for: service)
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral,
                                didDiscoverCharacteristicsFor service: CBService,
                                error: Error?) {
        let found = service.characteristics ?? []
        var descriptors: [DiscoveredCharacteristic] = []

        for characteristic in found {
            let properties = characteristic.properties
            let canNotify = properties.contains(.notify) || properties.contains(.indicate)
            descriptors.append(DiscoveredCharacteristic(
                serviceUUID: service.uuid.uuidString,
                uuid: characteristic.uuid.uuidString,
                canNotify: canNotify,
                canWrite: properties.contains(.write) || properties.contains(.writeWithoutResponse),
                canRead: properties.contains(.read)
            ))
        }

        Task { @MainActor in
            self.characteristics.append(contentsOf: descriptors)
            self.characteristics.sort { $0.id < $1.id }

            // Subscribe. With no configured characteristic we take everything
            // that notifies — that is the whole point of discovery mode.
            let wanted = self.profile.notifyCharacteristicUUID?
                .trimmingCharacters(in: .whitespaces).uppercased()
            for characteristic in found {
                let properties = characteristic.properties
                let canNotify = properties.contains(.notify) || properties.contains(.indicate)
                let matches = wanted == nil || wanted!.isEmpty
                    || characteristic.uuid.uuidString.uppercased() == wanted
                if canNotify && matches {
                    peripheral.setNotifyValue(true, for: characteristic)
                }
                if let writeUUID = self.profile.writeCharacteristicUUID?.uppercased(),
                   characteristic.uuid.uuidString.uppercased() == writeUUID {
                    self.writeCharacteristic = characteristic
                }
            }

            if let handshake = self.profile.handshakeHex, !handshake.isEmpty {
                // Give the stack a beat to finish enabling notifications, or
                // the reply to the handshake can be dropped.
                try? await Task.sleep(for: .milliseconds(300))
                self.send(hex: handshake)
            }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral,
                                didUpdateValueFor characteristic: CBCharacteristic,
                                error: Error?) {
        guard error == nil, let data = characteristic.value, !data.isEmpty else { return }
        let frame = CapturedFrame(
            timestamp: Date(),
            serviceUUID: characteristic.service?.uuid.uuidString ?? "?",
            characteristicUUID: characteristic.uuid.uuidString,
            data: data
        )
        Task { @MainActor in self.ingest(frame) }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral,
                                didUpdateNotificationStateFor characteristic: CBCharacteristic,
                                error: Error?) {
        let uuid = characteristic.uuid.uuidString
        let isNotifying = characteristic.isNotifying
        Task { @MainActor in
            if let index = self.characteristics.firstIndex(where: { $0.uuid == uuid }) {
                self.characteristics[index].isSubscribed = isNotifying
            }
        }
    }
}
