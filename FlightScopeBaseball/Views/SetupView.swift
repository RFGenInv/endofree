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
                Picker("Age", selection: Binding(
                    get: { profiles.hitter.level },
                    set: { value in
                        model.applyProfileChange {
                            $0.level = value
                            $0.fieldPreset = value.usualField
                        }
                    }
                )) {
                    ForEach(HitterLevel.allCases) { Text($0.rawValue).tag($0) }
                }
                LabeledContent("Counts as a hard hit", value: "\(Int(profiles.hitter.level.hardHitMPH))+ mph")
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
                Text("The Mevo+ often can't measure a baseball's spin. This value, for a 90 mph hit, fills in so distance can still be estimated. Slower hits are given less.")
            }

            Section {
                NavigationLink { AboutView() } label: {
                    Label("How this works", systemImage: "info.circle")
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
            Section("What is measured") {
                Text("Exit velocity, launch angle and direction come from the Mevo+ radar tracking the ball. They depend on the unit being aimed well and on the distances entered in the Mevo+ tab.")
                Text("\u{201C}Quick read\u{201D} means the unit only managed a first look at the ball, which is common when a net stops it early.")
            }
            Section("What is estimated") {
                Text("Distance and landing spot are calculated, not measured: the app works out how far a baseball hit that way would fly. The Mevo+ would give a golf ball's distance instead. Treat distances as rough, and best for comparing your own swings.")
                Text("When you hit into a net, the field shows where the ball would have landed without the net.")
                Text("Bat speed is a rough guide only. The unit is built to see a golf club.")
            }
            Section("Privacy") {
                Text("Swings are stored only on this device. Nothing is uploaded.")
            }
            Section("Credits") {
                Text("Mevo+ communication is based on ironsight by Eric Thill (MIT licence). This app is not made or endorsed by FlightScope.")
            }
        }
        .navigationTitle("How this works")
        .navigationBarTitleDisplayMode(.inline)
    }
}
