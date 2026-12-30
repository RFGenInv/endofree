import SwiftUI
import UniformTypeIdentifiers

struct SessionsView: View {
    @EnvironmentObject private var store: SessionStore
    @EnvironmentObject private var profiles: ProfileStore
    @State private var exportDocument: CSVDocument?
    @State private var isExporting = false

    var body: some View {
        List {
            if store.sessions.isEmpty {
                ContentUnavailableView(
                    "No sessions yet",
                    systemImage: "list.bullet.rectangle",
                    description: Text("Start a session on the Live tab and your swings will be saved here.")
                )
            }
            ForEach(store.sortedSessions) { session in
                NavigationLink(value: session.id) {
                    SessionRow(session: session, level: profiles.hitter.level)
                }
            }
            .onDelete(perform: delete)
        }
        .navigationTitle("Sessions")
        .navigationDestination(for: Session.ID.self) { id in
            if let session = store.sessions.first(where: { $0.id == id }) {
                SessionDetailView(sessionID: session.id)
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    exportDocument = CSVDocument(text: store.exportCSV(for: store.sortedSessions, level: profiles.hitter.level))
                    isExporting = true
                } label: {
                    Image(systemName: "square.and.arrow.up")
                }
                .disabled(store.sessions.isEmpty)
                .accessibilityLabel("Export all sessions as CSV")
            }
        }
        .fileExporter(isPresented: $isExporting, document: exportDocument,
                      contentType: .commaSeparatedText, defaultFilename: "swings") { _ in }
    }

    private func delete(at offsets: IndexSet) {
        let sorted = store.sortedSessions
        for index in offsets where sorted.indices.contains(index) {
            store.delete(sorted[index])
        }
    }
}

struct SessionRow: View {
    let session: Session
    let level: HitterLevel

    var body: some View {
        let stats = session.stats(for: level)
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(session.name).font(.headline)
                if session.isActive { Badge(text: "Live", color: .green) }
                Spacer()
                Text("\(stats.count)").font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 14) {
                metric("Avg EV", stats.avgExitVelocity, "mph", 1)
                metric("Max EV", stats.maxExitVelocity, "mph", 1)
                metric("Max Dist", stats.maxDistance, "ft", 0)
            }
        }
        .padding(.vertical, 4)
    }

    private func metric(_ label: String, _ value: Double?, _ unit: String, _ decimals: Int) -> some View {
        HStack(spacing: 3) {
            Text(label).font(.caption2).foregroundStyle(.secondary)
            Text(value.map { "\($0.formatted(decimals: decimals))\(unit)" } ?? "—")
                .font(.caption.weight(.semibold).monospacedDigit())
        }
    }
}
