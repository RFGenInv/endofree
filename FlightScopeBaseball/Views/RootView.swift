import SwiftUI

struct RootView: View {
    @State private var selection: Tab = Self.startingTab

    private static var startingTab: Tab {
        #if DEBUG
        UserDefaults.standard.string(forKey: "startTab").flatMap(Tab.init) ?? .live
        #else
        .live
        #endif
    }

    enum Tab: String { case live, spray, sessions, device, setup }

    var body: some View {
        TabView(selection: $selection) {
            NavigationStack { LiveView() }
                .tabItem { Label("Live", systemImage: "bolt.fill") }
                .tag(Tab.live)

            NavigationStack { SprayView() }
                .tabItem { Label("Spray", systemImage: "scope") }
                .tag(Tab.spray)

            NavigationStack { SessionsView() }
                .tabItem { Label("Sessions", systemImage: "list.bullet.rectangle") }
                .tag(Tab.sessions)

            NavigationStack { DeviceView() }
                .tabItem { Label("Mevo+", systemImage: "dot.radiowaves.left.and.right") }
                .tag(Tab.device)

            NavigationStack { SetupView() }
                .tabItem { Label("Setup", systemImage: "gearshape") }
                .tag(Tab.setup)
        }
    }
}

/// The full-history spray chart, with filters. Separate from the live screen
/// because the questions are different: live is "what did I just do", this is
/// "where do I hit the ball".
struct SprayView: View {
    @EnvironmentObject private var store: SessionStore
    @EnvironmentObject private var profiles: ProfileStore

    @State private var scope: Scope = .allTime
    @State private var minExitVelocity: Double = 0
    @State private var typeFilter: BattedBallType?
    @State private var selectedSwing: BaseballSwing?

    enum Scope: String, CaseIterable, Identifiable {
        case currentSession = "Session", lastTen = "Last 10", allTime = "All"
        var id: String { rawValue }
    }

    private var swings: [BaseballSwing] {
        var result: [BaseballSwing]
        switch scope {
        case .currentSession: result = store.activeSession?.swings ?? []
        case .lastTen:        result = Array(store.allSwings.prefix(10))
        case .allTime:        result = store.allSwings
        }
        if minExitVelocity > 0 {
            result = result.filter { $0.exitVelocityMPH >= minExitVelocity }
        }
        if let typeFilter {
            result = result.filter { $0.battedBallType == typeFilter }
        }
        return result
    }

    private var stats: SessionStats { SessionStats(swings: swings, level: profiles.hitter.level) }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                Picker("Scope", selection: $scope) {
                    ForEach(Scope.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)

                SprayChartView(
                    swings: swings,
                    field: profiles.hitter.field,
                    level: profiles.hitter.level,
                    highlighted: selectedSwing?.id,
                    showTrajectory: true,
                    onSelect: { selectedSwing = $0 }
                )

                ExitVelocityLegend(level: profiles.hitter.level)

                filters

                if swings.isEmpty {
                    ContentUnavailableView(
                        "Nothing to plot",
                        systemImage: "scope",
                        description: Text("Record some swings, or widen the filters.")
                    )
                } else {
                    summary
                }
            }
            .padding()
        }
        .navigationTitle("Spray Chart")
        .sheet(item: $selectedSwing) { swing in
            if let session = store.sessions.first(where: { session in
                session.swings.contains { $0.id == swing.id }
            }) {
                SwingDetailSheet(swing: swing, session: session)
            }
        }
    }

    private var filters: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Min exit velocity").font(.caption)
                Spacer()
                Text(minExitVelocity == 0 ? "any" : "\(minExitVelocity.formatted(decimals: 0)) mph")
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            Slider(value: $minExitVelocity, in: 0...110, step: 5)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    filterChip("All", isOn: typeFilter == nil) { typeFilter = nil }
                    ForEach(BattedBallType.allCases, id: \.self) { type in
                        filterChip(type.rawValue, isOn: typeFilter == type,
                                   color: Theme.color(for: type)) {
                            typeFilter = typeFilter == type ? nil : type
                        }
                    }
                }
            }
        }
        .padding(12)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    private func filterChip(_ label: String, isOn: Bool, color: Color = .accentColor,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.caption.weight(.medium))
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(isOn ? color.opacity(0.25) : Color.secondary.opacity(0.12),
                            in: Capsule())
                .foregroundStyle(isOn ? color : .secondary)
        }
        .buttonStyle(.plain)
    }

    private var summary: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                StatTile(label: "Balls", value: "\(stats.count)")
                StatTile(label: "Avg EV", value: stats.avgExitVelocity?.formatted(decimals: 1) ?? "—",
                         unit: "mph")
                StatTile(label: "Avg Dist", value: stats.avgDistance?.formatted(decimals: 0) ?? "—",
                         unit: "ft")
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("Where it goes").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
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
}
