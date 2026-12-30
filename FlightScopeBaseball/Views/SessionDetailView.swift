import SwiftUI
import Charts

struct SessionDetailView: View {
    let sessionID: Session.ID

    @EnvironmentObject private var store: SessionStore
    @EnvironmentObject private var profiles: ProfileStore
    @State private var selectedSwing: BaseballSwing?

    private var level: HitterLevel { profiles.hitter.level }
    private var session: Session? { store.sessions.first { $0.id == sessionID } }

    var body: some View {
        if let session {
            let stats = session.stats(for: level)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    sprayCard(session)
                    summary(stats)
                    launchAngleChart(session)
                    exitVelocityChart(session)
                    swingList(session)
                }
                .padding()
            }
            .navigationTitle(session.name)
            .navigationBarTitleDisplayMode(.inline)
            .sheet(item: $selectedSwing) { swing in
                SwingDetailSheet(swing: swing, session: session)
            }
        } else {
            ContentUnavailableView("Session not found", systemImage: "questionmark.folder")
        }
    }

    // MARK: - Cards

    private func sprayCard(_ session: Session) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Spray Chart").font(.headline)
            SprayChartView(
                swings: session.swings,
                field: profiles.hitter.field, level: level,
                highlighted: selectedSwing?.id,
                showTrajectory: true,
                onSelect: { selectedSwing = $0 }
            )
            HStack {
                ExitVelocityLegend(level: level)
                Spacer()
                Text("Tap a ball for detail").font(.caption2).foregroundStyle(.tertiary)
            }
        }
    }

    private func summary(_ stats: SessionStats) -> some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                StatTile(label: "Swings", value: "\(stats.count)")
                StatTile(label: "Avg EV", value: stats.avgExitVelocity?.formatted(decimals: 1) ?? "—",
                         unit: "mph")
                StatTile(label: "Top-Half EV",
                         value: stats.avgTopHalfExitVelocity?.formatted(decimals: 1) ?? "—",
                         unit: "mph", caption: "best 50%")
            }
            HStack(spacing: 10) {
                StatTile(label: "Max EV", value: stats.maxExitVelocity?.formatted(decimals: 1) ?? "—",
                         unit: "mph", accent: Theme.exitVelocityColor(stats.maxExitVelocity ?? 0, for: level))
                StatTile(label: "Hard Hit", value: stats.hardHitRate?.asPercent ?? "—",
                         caption: "\(Int(level.hardHitMPH))+ mph")
                StatTile(label: "Great Hits", value: stats.greatHitRate?.asPercent ?? "—",
                         caption: "hard, 10–30°")
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("Batted Ball Mix").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                ShareBar(segments: BattedBallType.allCases.map {
                    ShareBar.Segment($0.rawValue, stats.share(of: $0), Theme.color(for: $0))
                })
            }
            .padding(12)
            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
        }
    }

    /// Exit velocity against launch angle is the single most useful plot for a
    /// hitter: it shows whether the hard-hit balls are leaving at a good angle.
    private func launchAngleChart(_ session: Session) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Exit Velocity vs Launch Angle").font(.headline)
            Chart {
                RectangleMark(
                    xStart: .value("EV", level.hardHitMPH), xEnd: .value("EV", level.hardHitMPH * 1.3),
                    yStart: .value("LA", HitterLevel.goodLaunch.lowerBound),
                    yEnd: .value("LA", HitterLevel.goodLaunch.upperBound)
                )
                .foregroundStyle(.red.opacity(0.07))

                ForEach(session.swings) { swing in
                    PointMark(
                        x: .value("Exit Velocity", swing.exitVelocityMPH),
                        y: .value("Launch Angle", swing.launchAngleDeg)
                    )
                    .foregroundStyle(Theme.exitVelocityColor(swing.exitVelocityMPH, for: level))
                    .symbolSize(level.isGreatHit(swing) ? 90 : 45)
                }
            }
            .chartXAxisLabel("Exit velocity (mph)")
            .chartYAxisLabel("Launch angle (°)")
            .frame(height: 220)
            Text("The shaded box is a great hit: hard, and at a good angle.")
                .font(.caption2).foregroundStyle(.tertiary)
        }
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    private func exitVelocityChart(_ session: Session) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Exit Velocity by Swing").font(.headline)
            Chart {
                ForEach(Array(session.swings.enumerated()), id: \.element.id) { index, swing in
                    BarMark(
                        x: .value("Swing", index + 1),
                        y: .value("Exit Velocity", swing.exitVelocityMPH)
                    )
                    .foregroundStyle(Theme.exitVelocityColor(swing.exitVelocityMPH, for: level))
                }
                if let average = session.stats(for: level).avgExitVelocity {
                    RuleMark(y: .value("Average", average))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                        .foregroundStyle(.secondary)
                        .annotation(position: .top, alignment: .leading) {
                            Text("avg \(average.formatted(decimals: 1))")
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                }
            }
            .frame(height: 180)
        }
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    private func swingList(_ session: Session) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Swings").font(.headline)
            ForEach(Array(session.swings.enumerated().reversed()), id: \.element.id) { index, swing in
                Button { selectedSwing = swing } label: {
                    HStack(spacing: 12) {
                        Text("\(index + 1)")
                            .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            .frame(width: 24, alignment: .trailing)
                        Circle().fill(Theme.exitVelocityColor(swing.exitVelocityMPH, for: level))
                            .frame(width: 10, height: 10)
                        Text("\(swing.exitVelocityMPH.formatted(decimals: 1)) mph")
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                        Text("\(swing.launchAngleDeg.formatted(decimals: 0))°")
                            .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                        Spacer()
                        Text("\(swing.flight.carryFeet.formatted(decimals: 0)) ft")
                            .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                        Image(systemName: swing.battedBallType.symbol)
                            .font(.caption).foregroundStyle(Theme.color(for: swing.battedBallType))
                    }
                    .padding(.vertical, 6)
                }
                .buttonStyle(.plain)
                Divider()
            }
        }
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 16))
    }
}

struct SwingDetailSheet: View {
    let swing: BaseballSwing
    let session: Session

    @EnvironmentObject private var store: SessionStore
    @EnvironmentObject private var profiles: ProfileStore
    @Environment(\.dismiss) private var dismiss

    private var level: HitterLevel { profiles.hitter.level }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    HeroMetric(value: swing.exitVelocityMPH, label: "Exit Velocity", unit: "mph", level: level)

                    HStack(spacing: 8) {
                        if level.isGreatHit(swing) { Badge(text: "Great hit", color: .red) }
                        if swing.flight.isHomeRun { Badge(text: "Home Run", color: .yellow) }
                        if swing.flight.isFoul { Badge(text: "Foul", color: .gray) }
                        Badge(text: swing.battedBallType.rawValue,
                              color: Theme.color(for: swing.battedBallType))
                    }

                    SprayChartView(swings: [swing], field: profiles.hitter.field, level: level,
                                   highlighted: swing.id, showTrajectory: true)

                    Grid(horizontalSpacing: 10, verticalSpacing: 10) {
                        GridRow {
                            StatTile(label: "Launch", value: swing.launchAngleDeg.formatted(decimals: 1), unit: "°")
                            StatTile(label: "Spray", value: swing.sprayAngleDeg.formatted(decimals: 1), unit: "°",
                                     caption: "\(swing.field.rawValue) field")
                        }
                        GridRow {
                            StatTile(label: "Carry", value: swing.flight.carryFeet.formatted(decimals: 0), unit: "ft")
                            StatTile(label: "Apex", value: swing.flight.apexFeet.formatted(decimals: 0), unit: "ft")
                        }
                        GridRow {
                            StatTile(label: "Hang Time",
                                     value: swing.flight.hangTimeSeconds.formatted(decimals: 2), unit: "s")
                            StatTile(label: "Bat Speed",
                                     value: swing.batSpeedMPH?.formatted(decimals: 1) ?? "—", unit: "mph")
                        }
                        GridRow {
                            StatTile(label: "Backspin",
                                     value: swing.backspinRPM?.formatted(decimals: 0) ?? "—", unit: "rpm")
                            StatTile(label: "Sidespin",
                                     value: swing.sidespinRPM?.formatted(decimals: 0) ?? "—", unit: "rpm")
                        }
                    }

                    if swing.source != .device {
                        Label("This swing was \(swing.source == .simulated ? "generated by the demo simulator" : "entered by hand") — not measured.",
                              systemImage: "info.circle")
                            .font(.caption).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding()
            }
            .navigationTitle(swing.timestamp.formatted(date: .abbreviated, time: .shortened))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                ToolbarItem(placement: .destructiveAction) {
                    Button("Delete", role: .destructive) {
                        store.deleteSwing(swing, from: session)
                        dismiss()
                    }
                }
            }
        }
    }
}
