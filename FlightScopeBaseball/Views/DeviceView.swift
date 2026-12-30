import SwiftUI

struct DeviceView: View {
    @EnvironmentObject private var connection: MevoConnection
    @EnvironmentObject private var profiles: ProfileStore
    @EnvironmentObject private var simulator: SwingSimulator

    var body: some View {
        List {
            statusSection
            if !connection.state.isLive { stepsSection }
            spaceSection
            troubleshootingSection
            demoSection
        }
        .navigationTitle("Mevo+")
        .onChange(of: profiles.hitter.mevo) { _, settings in connection.update(settings) }
    }

    private var statusSection: some View {
        Section {
            Label(connection.state.label, systemImage: connection.state.systemImage)
                .foregroundStyle(connection.state.isLive ? .green : .primary)
            if case .failed(let reason) = connection.state {
                Text(reason).font(.footnote).foregroundStyle(.secondary)
            }
            if connection.state.isOff {
                Button("Connect") { connection.connect(with: profiles.hitter.mevo) }
                    .buttonStyle(.borderedProminent)
            } else {
                Button("Disconnect", role: .destructive) { connection.disconnect() }
            }
            if let battery = connection.status.batteryPercent {
                LabeledContent("Battery", value: "\(battery)%\(connection.status.isCharging == true ? ", charging" : "")")
            }
            if let tilt = connection.status.tiltDeg, let roll = connection.status.rollDeg {
                LabeledContent("Tilt", value: "\(tilt.formatted(decimals: 1))° (aim for 10.5 to 13.5)")
                LabeledContent("Side lean", value: "\(roll.formatted(decimals: 1))° (within 1.5 of level)")
            }
        }
    }

    private var stepsSection: some View {
        Section("How to connect") {
            Label("Turn on the Mevo+ and close the FS Golf app completely.", systemImage: "1.circle")
            Label("In the Settings app, tap Wi-Fi and join the network that starts with \u{201C}FS M2\u{201D}. The password is the serial number printed on the back of the unit.", systemImage: "2.circle")
            Label("If it warns there's no internet, choose to stay connected.", systemImage: "3.circle")
            Label("Come back here and tap Connect. Allow Local Network access when asked. Getting ready can take up to a minute.", systemImage: "4.circle")
        }
        .font(.callout)
    }

    private var spaceSection: some View {
        Section {
            Picker("Hitting into", selection: $profiles.hitter.mevo.space) {
                ForEach(MevoSettings.Space.allCases) { Text($0.rawValue).tag($0) }
            }
            Stepper(value: $profiles.hitter.mevo.distanceToBallFeet, in: 6...12, step: 0.5) {
                LabeledContent("Mevo+ to ball",
                               value: "\(profiles.hitter.mevo.distanceToBallFeet.formatted(decimals: 1)) ft")
            }
            Stepper(value: $profiles.hitter.mevo.surfaceHeightInches, in: 0...10, step: 1) {
                LabeledContent("Ball above Mevo+",
                               value: "\(profiles.hitter.mevo.surfaceHeightInches.formatted(decimals: 0)) in")
            }
        } header: {
            Text("Your setup")
        } footer: {
            Text("Measure these; they affect accuracy. Leave the height at 0 when the ball is level with the Mevo+. Changing anything here reconnects.")
        }
    }

    private var troubleshootingSection: some View {
        Section("Troubleshooting") {
            NavigationLink("Connection log") { ConnectionLogView() }
        }
    }

    private var demoSection: some View {
        Section {
            Toggle("Demo swings", isOn: Binding(
                get: { simulator.isRunning },
                set: { $0 ? simulator.start() : simulator.stop() }
            ))
            if simulator.isRunning {
                VStack(alignment: .leading) {
                    Text("Average exit velocity: \(simulator.meanExitVelocity.formatted(decimals: 0)) mph")
                        .font(.caption)
                    Slider(value: $simulator.meanExitVelocity, in: 30...105)
                }
            }
        } header: {
            Text("Demo")
        } footer: {
            Text("Made-up swings for trying the app without the Mevo+. They are labelled as simulated.")
        }
    }
}

struct ConnectionLogView: View {
    @EnvironmentObject private var connection: MevoConnection

    var body: some View {
        List {
            if connection.log.isEmpty {
                Text("Nothing yet. Tap Connect first.").foregroundStyle(.secondary)
            }
            ForEach(Array(connection.log.enumerated().reversed()), id: \.offset) { _, line in
                Text(line).font(.caption.monospaced())
            }
        }
        .navigationTitle("Connection log")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ShareLink(item: connection.log.joined(separator: "\n"))
                .disabled(connection.log.isEmpty)
        }
    }
}
