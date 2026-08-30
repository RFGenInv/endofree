import SwiftUI

/// Where the captured protocol gets turned into a working decoder, without a
/// rebuild. Everything on this screen edits the persisted `BLEProfile`.
struct DecoderSetupView: View {
    @EnvironmentObject private var profiles: ProfileStore
    @EnvironmentObject private var connection: MevoConnection

    @State private var newKey = ""
    @State private var newKeyMetric: MetricKey = .ballSpeed
    @State private var replayResults: [LaunchMonitorReading] = []

    private var profile: Binding<BLEProfile> { $profiles.bleProfile }

    var body: some View {
        Form {
            Section {
                TextField("Profile name", text: profile.name)
                TextField("Notify characteristic UUID",
                          text: profile.notifyCharacteristicUUID.orEmpty)
                    .font(.callout.monospaced())
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.characters)
                TextField("Write characteristic UUID (optional)",
                          text: profile.writeCharacteristicUUID.orEmpty)
                    .font(.callout.monospaced())
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.characters)
                TextField("Handshake bytes, hex (optional)", text: profile.handshakeHex.orEmpty)
                    .font(.callout.monospaced())
                    .autocorrectionDisabled()
            } header: {
                Text("Connection")
            } footer: {
                Text("Leave the notify UUID blank to subscribe to every notifying characteristic — that is what you want while you are still exploring. A handshake is only needed if the unit stays silent until told to stream.")
            }

            Section("Payload format") {
                Picker("Mode", selection: profile.decoder.mode) {
                    ForEach(FrameDecoderSpec.Mode.allCases) { Text($0.rawValue).tag($0) }
                }
                TextField("Frame header, hex (optional)", text: profile.decoder.frameHeaderHex)
                    .font(.callout.monospaced()).autocorrectionDisabled()
                Stepper("Expected length: \(profile.wrappedValue.decoder.expectedLength == 0 ? "any" : "\(profile.wrappedValue.decoder.expectedLength)")",
                        value: profile.decoder.expectedLength, in: 0...512)
            }

            switch profiles.bleProfile.decoder.mode {
            case .json, .text: keyMapSection
            case .binary:      binaryFieldSection
            case .unconfigured: unconfiguredSection
            }

            Section {
                Button {
                    replayResults = connection.replayCapturedFrames()
                } label: {
                    Label("Test against \(connection.frames.count) captured frames",
                          systemImage: "play.circle")
                }
                .disabled(connection.frames.isEmpty)

                if !replayResults.isEmpty {
                    ForEach(Array(replayResults.prefix(10).enumerated()), id: \.offset) { _, reading in
                        VStack(alignment: .leading, spacing: 2) {
                            Text("EV \(reading.ballSpeedMPH?.formatted(decimals: 1) ?? "—") mph")
                                .font(.subheadline.weight(.semibold))
                            Text("LA \(reading.verticalLaunchDeg?.formatted(decimals: 1) ?? "—")°  ·  Spray \(reading.horizontalLaunchDeg?.formatted(decimals: 1) ?? "—")°  ·  Spin \(reading.spinRateRPM?.formatted(decimals: 0) ?? "—")")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                } else if connection.frames.isEmpty == false {
                    Text("Run the test to see what the current settings produce. If nothing comes out, the header filter or the ball-speed field is probably wrong — ball speed is required.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            } header: {
                Text("Dry Run")
            } footer: {
                Text("Replays frames you already captured through the current decoder. Nothing is saved to a session, so it is safe to iterate.")
            }

            Section("Unit conversions") {
                ForEach(MetricKey.allCases) { metric in
                    HStack {
                        Text(metric.baseballName).font(.callout)
                        Spacer()
                        TextField("1.0", value: Binding(
                            get: { profiles.bleProfile.decoder.unitScale[metric] ?? 1 },
                            set: { profiles.bleProfile.decoder.unitScale[metric] = $0 }
                        ), format: .number)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 80)
                        .keyboardType(.decimalPad)
                    }
                }
                Text("Multiplier applied after decoding. Use 2.23694 to turn m/s into mph, or 1.15078 for km/h… whichever the unit turns out to send.")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Frame Decoder")
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - Sections

    private var unconfiguredSection: some View {
        Section {
            Label("No decoder configured", systemImage: "exclamationmark.triangle")
                .foregroundStyle(.orange)
            Text("Swings will not be recorded from the device until this is set up. Use the Capture Lab to see what your Mevo+ sends, then pick a mode above. Demo mode and manual entry work regardless.")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private var keyMapSection: some View {
        Section {
            ForEach(Array(profiles.bleProfile.decoder.keyMap.keys.sorted()), id: \.self) { key in
                HStack {
                    Text(key).font(.callout.monospaced())
                    Spacer()
                    Text(profiles.bleProfile.decoder.keyMap[key]?.baseballName ?? "")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .swipeActions {
                    Button("Delete", role: .destructive) {
                        profiles.bleProfile.decoder.keyMap.removeValue(forKey: key)
                    }
                }
            }
            HStack {
                TextField("device key", text: $newKey)
                    .font(.callout.monospaced()).autocorrectionDisabled()
                Picker("", selection: $newKeyMetric) {
                    ForEach(MetricKey.allCases) { Text($0.baseballName).tag($0) }
                }
                .labelsHidden()
                Button {
                    let trimmed = newKey.trimmingCharacters(in: .whitespaces)
                    guard !trimmed.isEmpty else { return }
                    profiles.bleProfile.decoder.keyMap[trimmed] = newKeyMetric
                    newKey = ""
                } label: {
                    Image(systemName: "plus.circle.fill")
                }
                .disabled(newKey.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        } header: {
            Text("Key mapping")
        } footer: {
            Text("Matching ignores case and punctuation, so `ball_speed` also matches `ballSpeed`.")
        }
    }

    private var binaryFieldSection: some View {
        Section {
            ForEach($profiles.bleProfile.decoder.fields) { $field in
                VStack(alignment: .leading, spacing: 8) {
                    Picker("Metric", selection: $field.metric) {
                        ForEach(MetricKey.allCases) { Text($0.baseballName).tag($0) }
                    }
                    HStack {
                        Stepper("Offset \(field.byteOffset)", value: $field.byteOffset, in: 0...511)
                    }
                    Picker("Type", selection: $field.type) {
                        ForEach(NumericType.allCases) { Text($0.rawValue).tag($0) }
                    }
                    HStack {
                        Text("Scale").font(.caption)
                        TextField("1.0", value: $field.scale, format: .number)
                            .multilineTextAlignment(.trailing).keyboardType(.decimalPad)
                        Text("Offset").font(.caption)
                        TextField("0.0", value: $field.offset, format: .number)
                            .multilineTextAlignment(.trailing).keyboardType(.decimalPad)
                    }
                }
                .padding(.vertical, 4)
            }
            .onDelete { profiles.bleProfile.decoder.fields.remove(atOffsets: $0) }

            Button {
                profiles.bleProfile.decoder.fields.append(
                    BinaryFieldSpec(metric: .ballSpeed, byteOffset: 0, type: .uint16le, scale: 0.1)
                )
            } label: {
                Label("Add field", systemImage: "plus")
            }
        } header: {
            Text("Binary fields")
        } footer: {
            Text("Expand a frame in the Capture Lab to see every offset read as each numeric type. Find the one that tracks your real exit velocity and enter it here.")
        }
    }
}

extension Binding where Value == String? {
    /// Text fields need a non-optional string; the underlying model wants nil
    /// to mean "not configured", and an empty field is exactly that.
    var orEmpty: Binding<String> {
        Binding<String>(
            get: { wrappedValue ?? "" },
            set: { wrappedValue = $0.isEmpty ? nil : $0 }
        )
    }
}
