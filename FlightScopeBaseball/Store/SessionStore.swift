import Foundation
import Combine

/// Sessions on disk, as one JSON file in Application Support.
///
/// A few hundred swings of JSON is a handful of kilobytes, so a database would
/// be overkill; what matters is that a session survives the app being killed
/// mid-round, which is why every mutation writes through immediately.
@MainActor
final class SessionStore: ObservableObject {
    @Published private(set) var sessions: [Session] = []
    @Published var activeSessionID: Session.ID?

    private let fileURL: URL
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    var activeSession: Session? {
        guard let activeSessionID else { return nil }
        return sessions.first { $0.id == activeSessionID }
    }

    /// Newest first, which is the order every screen wants.
    var sortedSessions: [Session] {
        sessions.sorted { $0.startedAt > $1.startedAt }
    }

    init(filename: String = "sessions.json") {
        let directory = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        fileURL = directory.appendingPathComponent(filename)
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        decoder.dateDecodingStrategy = .iso8601
        load()
    }

    // MARK: - Session lifecycle

    @discardableResult
    func startSession(named name: String? = nil) -> Session {
        endActiveSession()
        let session = Session(name: name ?? Session.defaultName())
        sessions.append(session)
        activeSessionID = session.id
        save()
        return session
    }

    func endActiveSession() {
        guard let index = sessions.firstIndex(where: { $0.id == activeSessionID }) else { return }
        sessions[index].endedAt = Date()
        activeSessionID = nil
        save()
    }

    func resume(_ session: Session) {
        guard let index = sessions.firstIndex(where: { $0.id == session.id }) else { return }
        sessions[index].endedAt = nil
        activeSessionID = session.id
        save()
    }

    // MARK: - Swings

    /// Adds a swing, opening a session first if the user just started hitting
    /// without pressing anything.
    func record(_ swing: BaseballSwing) {
        if activeSessionID == nil { startSession() }
        guard let index = sessions.firstIndex(where: { $0.id == activeSessionID }) else { return }
        sessions[index].swings.append(swing)
        save()
    }

    func deleteSwing(_ swing: BaseballSwing, from session: Session) {
        guard let index = sessions.firstIndex(where: { $0.id == session.id }) else { return }
        sessions[index].swings.removeAll { $0.id == swing.id }
        save()
    }

    func delete(_ session: Session) {
        sessions.removeAll { $0.id == session.id }
        if activeSessionID == session.id { activeSessionID = nil }
        save()
    }

    func rename(_ session: Session, to name: String) {
        guard let index = sessions.firstIndex(where: { $0.id == session.id }) else { return }
        sessions[index].name = name
        save()
    }

    func updateNotes(_ notes: String, for session: Session) {
        guard let index = sessions.firstIndex(where: { $0.id == session.id }) else { return }
        sessions[index].notes = notes
        save()
    }

    /// Re-runs the physics over every stored swing. Called when the hitter
    /// changes park or conditions, so history stays comparable to new swings.
    func recomputeAllFlights(with profile: HitterProfile) {
        for sessionIndex in sessions.indices {
            for swingIndex in sessions[sessionIndex].swings.indices {
                sessions[sessionIndex].swings[swingIndex] = SwingBuilder.recompute(
                    sessions[sessionIndex].swings[swingIndex], profile: profile
                )
            }
        }
        save()
    }

    var allSwings: [BaseballSwing] {
        sessions.flatMap(\.swings).sorted { $0.timestamp > $1.timestamp }
    }

    // MARK: - Export

    func exportCSV(for sessions: [Session], level: HitterLevel) -> String {
        var lines = ["session,timestamp,exit_velocity_mph,launch_angle_deg,spray_angle_deg,"
                   + "bat_speed_mph,backspin_rpm,sidespin_rpm,carry_ft,apex_ft,hang_time_s,"
                   + "batted_ball_type,field,great_hit,source"]
        let formatter = ISO8601DateFormatter()
        for session in sessions {
            for swing in session.swings {
                let fields: [String] = [
                    Self.csvField(session.name),
                    formatter.string(from: swing.timestamp),
                    String(format: "%.1f", swing.exitVelocityMPH),
                    String(format: "%.1f", swing.launchAngleDeg),
                    String(format: "%.1f", swing.sprayAngleDeg),
                    swing.batSpeedMPH.map { String(format: "%.1f", $0) } ?? "",
                    swing.backspinRPM.map { String(format: "%.0f", $0) } ?? "",
                    swing.sidespinRPM.map { String(format: "%.0f", $0) } ?? "",
                    String(format: "%.1f", swing.flight.carryFeet),
                    String(format: "%.1f", swing.flight.apexFeet),
                    String(format: "%.2f", swing.flight.hangTimeSeconds),
                    swing.battedBallType.rawValue,
                    swing.field.rawValue,
                    level.isGreatHit(swing) ? "yes" : "no",
                    swing.source.rawValue
                ]
                lines.append(fields.joined(separator: ","))
            }
        }
        return lines.joined(separator: "\n")
    }

    /// Quotes free text, and defuses names a spreadsheet would run as a formula.
    private static func csvField(_ text: String) -> String {
        let safe = text.first.map { "=+-@".contains($0) } == true ? "'" + text : text
        return "\"" + safe.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    // MARK: - Disk

    private func load() {
        guard let data = try? Data(contentsOf: fileURL), !data.isEmpty else { return }
        do {
            sessions = try decoder.decode([Session].self, from: data)
        } catch {
            // A file we cannot parse must not brick the app — but starting
            // empty would let the next save overwrite the user's whole history
            // with nothing. Move it aside first so the data is recoverable.
            let backup = fileURL.deletingLastPathComponent()
                .appendingPathComponent("sessions-unreadable-\(Int(Date().timeIntervalSince1970)).json")
            try? FileManager.default.moveItem(at: fileURL, to: backup)
            sessions = []
        }
        activeSessionID = sessions.first(where: \.isActive)?.id
    }

    private func save() {
        guard let data = try? encoder.encode(sessions) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}
