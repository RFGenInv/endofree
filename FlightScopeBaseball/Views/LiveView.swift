import SwiftUI

/// The cage screen: giant exit velocity, where the last ball landed, and the
/// running totals for the session.
struct LiveView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var store: SessionStore
    @EnvironmentObject private var profiles: ProfileStore
    @EnvironmentObject private var connection: MevoConnection
    @EnvironmentObject private var simulator: SwingSimulator

    @State private var showManualEntry = false

    private var level: HitterLevel { profiles.hitter.level }
    private var sessionSwings: [BaseballSwing] { store.activeSession?.swings ?? [] }
    private var stats: SessionStats { SessionStats(swings: sessionSwings, level: level) }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                statusBar
                missedRead
                heroCard
                sessionControls
                if !sessionSwings.isEmpty {
                    chartCard
                    statsGrid
                }
                if sessionSwings.isEmpty { emptyState }
            }
            .padding()
        }
        .navigationTitle("Live")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { showManualEntry = true } label: { Image(systemName: "plus.circle") }
                    .accessibilityLabel("Log a swing by hand")
            }
        }
        .sheet(isPresented: $showManualEntry) { ManualEntrySheet() }
        .animation(.snappy, value: model.latestSwing?.id)
    }

    // MARK: - Pieces

    private var statusBar: some View {
        HStack(spacing: 8) {
            Image(systemName: connection.state.systemImage)
                .foregroundStyle(connection.state.isLive ? .green : .secondary)
            Text(connection.state.label).font(.footnote).foregroundStyle(.secondary)
            Spacer()
            if simulator.isRunning {
                Badge(text: "Demo data", color: .orange)
            }
        }
    }

    @ViewBuilder
    private var missedRead: some View {
        if let notice = connection.notice {
            Label(notice, systemImage: "questionmark.circle")
                .font(.footnote).foregroundStyle(.orange)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var heroCard: some View {
        VStack(spacing: 14) {
            HeroMetric(value: model.latestSwing?.exitVelocityMPH,
                       label: "Exit Velocity", unit: "mph", level: level)

            if let swing = model.latestSwing {
                HStack(spacing: 10) {
                    if level.isGreatHit(swing) { Badge(text: "Great hit", color: .red) }
                    if swing.flight.isHomeRun { Badge(text: "Home Run", color: .yellow) }
                    if swing.flight.isFoul { Badge(text: "Foul", color: .gray) }
                    if swing.source == .simulated { Badge(text: "Simulated", color: .orange) }
                    if swing.rawReading?.isPreliminary == true { Badge(text: "Quick read", color: .orange) }
                    if swing.source == .manual { Badge(text: "Manual", color: .blue) }
                }

                HStack(spacing: 10) {
                    StatTile(label: "Launch", value: swing.launchAngleDeg.formatted(decimals: 1),
                             unit: "°", caption: swing.battedBallType.rawValue)
                    StatTile(label: "Distance", value: swing.flight.carryFeet.formatted(decimals: 0),
                             unit: "ft", caption: "\(swing.flight.hangTimeSeconds.formatted(decimals: 1))s hang")
                    StatTile(label: sprayLabel(for: swing),
                             value: abs(swing.sprayAngleDeg).formatted(decimals: 1),
                             unit: "°", caption: "\(swing.field.rawValue) field")
                }

                if let batSpeed = swing.batSpeedMPH {
                    HStack(spacing: 10) {
                        StatTile(label: "Bat Speed", value: batSpeed.formatted(decimals: 1), unit: "mph",
                                 caption: swing.batSpeedIsReliable ? nil : "rough guide only")
                        if let smash = swing.smashFactor {
                            StatTile(label: "Smash", value: smash.formatted(decimals: 2))
                        }
                        if let spin = swing.backspinRPM {
                            StatTile(label: "Backspin", value: spin.formatted(decimals: 0), unit: "rpm")
                        }
                    }
                }
            }
        }
        .padding()
        .frame(maxWidth: .infinity)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 20))
    }

    /// Pull and oppo depend on which side the hitter stands on, so the label
    /// changes rather than making the hitter do the mental flip.
    private func sprayLabel(for swing: BaseballSwing) -> String {
        let handedness = profiles.hitter.handedness
        if swing.field == .center { return "Spray" }
        return swing.field == handedness.pullSide ? "Pull" : "Oppo"
    }

    private var sessionControls: some View {
        HStack(spacing: 10) {
            if store.activeSession == nil {
                Button {
                    store.startSession()
                } label: {
                    Label("Start Session", systemImage: "play.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
            } else {
                Button(role: .destructive) {
                    store.endActiveSession()
                } label: {
                    Label("End Session", systemImage: "stop.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
        }
    }

    private var chartCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Where It Landed").font(.headline)
            SprayChartView(
                swings: sessionSwings,
                field: profiles.hitter.field,
                level: level,
                highlighted: model.latestSwing?.id,
                showTrajectory: true
            )
            ExitVelocityLegend(level: level)
        }
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 20))
    }

    private var statsGrid: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                StatTile(label: "Swings", value: "\(stats.count)")
                StatTile(label: "Avg EV",
                         value: stats.avgExitVelocity?.formatted(decimals: 1) ?? "—", unit: "mph")
                StatTile(label: "Max EV",
                         value: stats.maxExitVelocity?.formatted(decimals: 1) ?? "—", unit: "mph",
                         accent: Theme.exitVelocityColor(stats.maxExitVelocity ?? 0, for: level))
            }
            HStack(spacing: 10) {
                StatTile(label: "Avg LA",
                         value: stats.avgLaunchAngle?.formatted(decimals: 1) ?? "—", unit: "°")
                StatTile(label: "Hard Hit", value: stats.hardHitRate?.asPercent ?? "—",
                         caption: "\(Int(level.hardHitMPH))+ mph")
                StatTile(label: "Max Dist",
                         value: stats.maxDistance?.formatted(decimals: 0) ?? "—", unit: "ft")
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("Spray").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                let split = stats.spraySplit(for: profiles.hitter.handedness)
                ShareBar(segments: [
                    .init("Pull", split.pull, .orange),
                    .init("Center", split.center, .green),
                    .init("Oppo", split.oppo, .blue)
                ])
            }
            .padding(12)
            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "figure.baseball")
                .font(.system(size: 44)).foregroundStyle(.secondary)
            Text("No swings yet").font(.headline)
            Text(connection.state.isLive
                 ? "Your Mevo+ is ready. Hit a ball and it will show up here."
                 : "Connect in the Mevo+ tab, or start demo swings to try the app out.")
                .font(.footnote).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button {
                simulator.isRunning ? simulator.stop() : simulator.start()
            } label: {
                Label(simulator.isRunning ? "Stop Demo Swings" : "Start Demo Swings",
                      systemImage: simulator.isRunning ? "stop.circle" : "wand.and.stars")
            }
            .buttonStyle(.bordered)
        }
        .padding(.vertical, 32)
    }
}

/// Log a ball the unit missed, or try the app with no hardware at all.
struct ManualEntrySheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var exitVelocity: Double = 45
    @State private var launchAngle: Double = 18
    @State private var sprayAngle: Double = 0

    var body: some View {
        NavigationStack {
            Form {
                Section("Exit Velocity") {
                    slider(value: $exitVelocity, range: 15...125, unit: "mph", decimals: 1)
                }
                Section("Launch Angle") {
                    slider(value: $launchAngle, range: -30...60, unit: "°", decimals: 1)
                }
                Section {
                    slider(value: $sprayAngle, range: -45...45, unit: "°", decimals: 1)
                } header: {
                    Text("Spray Angle")
                } footer: {
                    Text("Negative pulls toward left field, positive toward right field.")
                }
            }
            .navigationTitle("Log a Swing")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        model.recordManualSwing(exitVelocity: exitVelocity,
                                                launchAngle: launchAngle,
                                                sprayAngle: sprayAngle)
                        dismiss()
                    }
                }
            }
        }
    }

    private func slider(value: Binding<Double>, range: ClosedRange<Double>,
                        unit: String, decimals: Int) -> some View {
        VStack {
            Text("\(value.wrappedValue.formatted(decimals: decimals)) \(unit)")
                .font(.title3.weight(.semibold).monospacedDigit())
            Slider(value: value, in: range)
        }
    }
}
