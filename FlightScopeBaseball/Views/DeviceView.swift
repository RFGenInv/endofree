import SwiftUI

struct DeviceView: View {
    @EnvironmentObject private var connection: MevoConnection
    @EnvironmentObject private var simulator: SwingSimulator

    var body: some View {
        List {
            Section {
                HStack {
                    Image(systemName: connection.state.systemImage)
                        .foregroundStyle(connection.state.isConnected ? .green : .secondary)
                    Text(connection.state.label)
                    Spacer()
                    if connection.state.isConnected {
                        Button("Disconnect") { connection.disconnect() }
                            .buttonStyle(.bordered).controlSize(.small)
                    }
                }
                if let lastFrameAt = connection.lastFrameAt {
                    LabeledContent("Last frame",
                                   value: lastFrameAt.formatted(date: .omitted, time: .standard))
                        .font(.footnote)
                }
            } header: {
                Text("Status")
            }

            Section {
                if connection.discoveredDevices.isEmpty {
                    Text("Nothing found yet. Make sure the Mevo+ is powered on and not already paired to the FlightScope app — a Bluetooth device will only talk to one host at a time.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                ForEach(connection.discoveredDevices) { device in
                    Button { connection.connect(to: device) } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(device.name).font(.body)
                                    if device.isLikelyMevo { Badge(text: "Likely", color: .green) }
                                }
                                if !device.advertisedServices.isEmpty {
                                    Text(device.advertisedServices.joined(separator: ", "))
                                        .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                                }
                            }
                            Spacer()
                            SignalStrength(rssi: device.rssi)
                        }
                    }
                    .buttonStyle(.plain)
                }
            } header: {
                HStack {
                    Text("Nearby Devices")
                    Spacer()
                    Button(isScanning ? "Stop" : "Scan") {
                        isScanning ? connection.stopScan() : connection.startScan()
                    }
                    .font(.caption)
                }
            }

            if connection.state.isConnected {
                Section("Characteristics") {
                    if connection.characteristics.isEmpty {
                        Text("Discovering…").font(.footnote).foregroundStyle(.secondary)
                    }
                    ForEach(connection.characteristics) { characteristic in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(characteristic.uuid).font(.caption.monospaced())
                                Text("service \(characteristic.serviceUUID) · \(characteristic.propertySummary)")
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if characteristic.canNotify {
                                Toggle("", isOn: Binding(
                                    get: { characteristic.isSubscribed },
                                    set: { connection.setSubscription($0, for: characteristic) }
                                ))
                                .labelsHidden()
                            }
                        }
                    }
                }
            }

            Section {
                NavigationLink { CaptureLabView() } label: {
                    Label("Capture Lab", systemImage: "waveform.badge.magnifyingglass")
                }
                NavigationLink { DecoderSetupView() } label: {
                    Label("Frame Decoder", systemImage: "chevron.left.forwardslash.chevron.right")
                }
            } header: {
                Text("Protocol")
            } footer: {
                Text("FlightScope doesn't publish a Mevo+ SDK, so the app has to learn the data format from your unit. Capture some frames while you hit, then map the fields.")
            }

            Section {
                Toggle("Demo data", isOn: Binding(
                    get: { simulator.isRunning },
                    set: { $0 ? simulator.start() : simulator.stop() }
                ))
                if simulator.isRunning {
                    VStack(alignment: .leading) {
                        Text("Average exit velocity: \(simulator.meanExitVelocity.formatted(decimals: 0)) mph")
                            .font(.caption)
                        Slider(value: $simulator.meanExitVelocity, in: 60...105)
                    }
                    VStack(alignment: .leading) {
                        Text("Every \(simulator.intervalSeconds.formatted(decimals: 0))s").font(.caption)
                        Slider(value: $simulator.intervalSeconds, in: 1...15)
                    }
                }
                Button("Generate one swing") { simulator.fireOnce() }
            } header: {
                Text("Demo Mode")
            } footer: {
                Text("Generates realistic swings so you can use every screen without the device. Anything it produces is tagged as simulated.")
            }
        }
        .navigationTitle("Device")
    }

    private var isScanning: Bool {
        if case .scanning = connection.state { return true }
        return false
    }
}

struct SignalStrength: View {
    let rssi: Int

    /// RSSI is negative dBm; closer to zero is stronger.
    private var bars: Int {
        switch rssi {
        case (-55)...:   4
        case (-67)..<(-55): 3
        case (-80)..<(-67): 2
        default:         1
        }
    }

    var body: some View {
        HStack(spacing: 2) {
            ForEach(1...4, id: \.self) { index in
                Capsule()
                    .fill(index <= bars ? Color.accentColor : Color.secondary.opacity(0.25))
                    .frame(width: 3, height: CGFloat(4 + index * 3))
            }
        }
        .accessibilityLabel("Signal strength \(bars) of 4")
    }
}
