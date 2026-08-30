import SwiftUI

struct SetupView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var profiles: ProfileStore
    @EnvironmentObject private var store: SessionStore

    var body: some View {
        Form {
            Section("Hitter") {
                TextField("Name", text: $profiles.hitter.name)
                Picker("Bats", selection: $profiles.hitter.handedness) {
                    ForEach(Handedness.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
            }

            Section {
                Toggle("Mirror spray direction", isOn: Binding(
                    get: { profiles.hitter.mirrorSpray },
                    set: { value in model.applyProfileChange { $0.mirrorSpray = value } }
                ))
                VStack(alignment: .leading) {
                    HStack {
                        Text("Aim offset")
                        Spacer()
                        Text("\(profiles.hitter.sprayOffsetDeg.formatted(decimals: 1))°")
                            .foregroundStyle(.secondary).monospacedDigit()
                    }
                    Slider(
                        value: Binding(
                            get: { profiles.hitter.sprayOffsetDeg },
                            set: { value in model.applyProfileChange { $0.sprayOffsetDeg = value } }
                        ),
                        in: -30...30, step: 0.5
                    )
                }
                Button("Reset aim to zero") {
                    model.applyProfileChange { $0.sprayOffsetDeg = 0 }
                }
                .disabled(profiles.hitter.sprayOffsetDeg == 0)
            } header: {
                Text("Aim Calibration")
            } footer: {
                Text("The Mevo+ measures direction against its own aim line, not against center field. If balls you hit straight show up pulled, dial the offset until they plot up the middle. Existing swings are re-plotted as you adjust.")
            }

            Section {
                Picker("Field", selection: Binding(
                    get: { profiles.hitter.fieldPreset },
                    set: { value in model.applyProfileChange { $0.fieldPreset = value } }
                )) {
                    ForEach(FieldDimensions.Preset.allCases) { Text($0.rawValue).tag($0) }
                }
                if profiles.hitter.fieldPreset == .custom {
                    fieldStepper("Left field line", \.leftFieldLine, 150...450)
                    fieldStepper("Left center", \.leftCenter, 150...500)
                    fieldStepper("Center field", \.centerField, 150...500)
                    fieldStepper("Right center", \.rightCenter, 150...500)
                    fieldStepper("Right field line", \.rightFieldLine, 150...450)
                    fieldStepper("Fence height", \.fenceHeightFeet, 3...40)
                    fieldStepper("Base path", \.basePathFeet, 45...100)
                }
            } header: {
                Text("Ballpark")
            } footer: {
                Text("Sets the fence the spray chart draws, and what counts as a home run.")
            }

            Section {
                VStack(alignment: .leading) {
                    HStack {
                        Text("Elevation")
                        Spacer()
                        Text("\(profiles.hitter.atmosphere.altitudeFeet.formatted(decimals: 0)) ft")
                            .foregroundStyle(.secondary).monospacedDigit()
                    }
                    Slider(value: atmosphereBinding(\.altitudeFeet), in: 0...6000, step: 50)
                }
                VStack(alignment: .leading) {
                    HStack {
                        Text("Temperature")
                        Spacer()
                        Text("\(profiles.hitter.atmosphere.temperatureF.formatted(decimals: 0))°F")
                            .foregroundStyle(.secondary).monospacedDigit()
                    }
                    Slider(value: atmosphereBinding(\.temperatureF), in: 20...110, step: 1)
                }
                VStack(alignment: .leading) {
                    HStack {
                        Text("Humidity")
                        Spacer()
                        Text("\(profiles.hitter.atmosphere.relativeHumidity.formatted(decimals: 0))%")
                            .foregroundStyle(.secondary).monospacedDigit()
                    }
                    Slider(value: atmosphereBinding(\.relativeHumidity), in: 0...100, step: 1)
                }
                LabeledContent("Air density",
                               value: "\((profiles.hitter.atmosphere.densityRatio * 100).formatted(decimals: 0))% of standard")
            } header: {
                Text("Conditions")
            } footer: {
                Text("Thin, warm air carries. These feed the trajectory model, so distances match the day you are actually hitting in.")
            }

            Section {
                VStack(alignment: .leading) {
                    HStack {
                        Text("Assumed backspin")
                        Spacer()
                        Text("\(profiles.hitter.assumedBackspinRPM.formatted(decimals: 0)) rpm")
                            .foregroundStyle(.secondary).monospacedDigit()
                    }
                    Slider(
                        value: Binding(
                            get: { profiles.hitter.assumedBackspinRPM },
                            set: { value in model.applyProfileChange { $0.assumedBackspinRPM = value } }
                        ),
                        in: 500...4000, step: 50
                    )
                }
            } header: {
                Text("When Spin Isn't Measured")
            } footer: {
                Text("The Mevo+ only reads spin when it can see the metallic sticker on the ball. Without it, this value is used so distance is still estimated rather than blank.")
            }

            Section {
                NavigationLink { AboutView() } label: {
                    Label("How this works & limitations", systemImage: "info.circle")
                }
            }
        }
        .navigationTitle("Setup")
    }

    private func fieldStepper(_ label: String,
                              _ keyPath: WritableKeyPath<FieldDimensions, Double>,
                              _ range: ClosedRange<Double>) -> some View {
        HStack {
            Text(label)
            Spacer()
            Text("\(profiles.hitter.customField[keyPath: keyPath].formatted(decimals: 0)) ft")
                .foregroundStyle(.secondary).monospacedDigit()
            Stepper("", value: Binding(
                get: { profiles.hitter.customField[keyPath: keyPath] },
                set: { value in model.applyProfileChange { $0.customField[keyPath: keyPath] = value } }
            ), in: range, step: 5)
            .labelsHidden()
        }
    }

    private func atmosphereBinding(_ keyPath: WritableKeyPath<Atmosphere, Double>) -> Binding<Double> {
        Binding(
            get: { profiles.hitter.atmosphere[keyPath: keyPath] },
            set: { value in model.applyProfileChange { $0.atmosphere[keyPath: keyPath] = value } }
        )
    }
}

struct AboutView: View {
    var body: some View {
        List {
            Section("The honest part") {
                Text("FlightScope does not publish a public SDK or Bluetooth specification for the Mevo+. This app cannot be shipped knowing your unit's data format — it has to learn it from your device.")
                Text("Everything downstream of that is real: once a frame decodes, the exit velocity, spray chart, physics and session history all work. Demo mode and manual entry work with no device at all.")
            }
            Section("Getting connected") {
                Label("Close the official FlightScope app first — a Bluetooth peripheral only talks to one host at a time.", systemImage: "1.circle")
                Label("Scan and connect on the Device tab.", systemImage: "2.circle")
                Label("Open the Capture Lab and hit a few balls.", systemImage: "3.circle")
                Label("Find the frame that only appears on contact, expand it, and look for a number matching your real exit velocity.", systemImage: "4.circle")
                Label("Enter that offset and type in the Frame Decoder, then use Dry Run to confirm.", systemImage: "5.circle")
            }
            Section("Reading baseball numbers off a golf device") {
                Text("Ball speed becomes exit velocity and vertical launch becomes launch angle — those transfer cleanly, because the radar is measuring the ball either way.")
                Text("Horizontal launch becomes spray angle, but it is measured against the unit's aim line. Use Aim Calibration so straight balls plot up the middle.")
                Text("Club speed is reported as bat speed. The unit is looking for a club head, so treat it as indicative; the app flags readings whose smash factor is implausible.")
                Text("Spin needs the metallic sticker on the ball. Without it, distance uses your assumed backspin.")
            }
            Section("Distance model") {
                Text("Carry is computed here, not taken from the device — a golf launch monitor models a golf ball. This app integrates a baseball trajectory with drag and Magnus lift, using the ball's mass and size, and your elevation, temperature and humidity.")
                Text("Aerodynamic coefficients are standard empirical fits for a baseball. Expect good relative accuracy; if you can compare against a measured distance, small differences are normal.")
            }
            Section("Privacy") {
                Text("Everything stays on the device. Sessions are a JSON file in the app's own storage, and nothing is uploaded anywhere.")
            }
        }
        .navigationTitle("About")
        .navigationBarTitleDisplayMode(.inline)
    }
}
