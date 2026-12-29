import Combine
import Foundation
import Network
import UIKit

/// The live link to the Mevo+ over the unit's own Wi-Fi network.
///
/// This class only moves bytes and keeps time. The conversation itself is
/// `MevoSession`, which is tested without a network.
@MainActor
final class MevoConnection: ObservableObject {
    enum State: Equatable {
        case disconnected
        case connecting
        case preparing
        case ready
        case reading
        case failed(String)
    }

    @Published private(set) var state: State = .disconnected
    @Published private(set) var status = MevoStatus()
    @Published private(set) var log: [String] = []
    /// The last thing worth telling the hitter that wasn't a hit.
    @Published private(set) var notice: String?

    /// One value per ball the unit actually tracked.
    let readings = PassthroughSubject<LaunchMonitorReading, Never>()

    /// Every Mevo+ uses this address on the network it creates.
    private static let host = NWEndpoint.Host("192.168.2.1")
    private static let port = NWEndpoint.Port(integerLiteral: 5100)

    private var link: NWConnection?
    private var session: MevoSession?
    private var settings = MevoSettings()
    private var timer: Timer?
    private var openDeadline: TimeInterval = 0
    private var reconnectAt: TimeInterval?
    private var wantsConnection = false

    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    // MARK: - Control

    func connect(with settings: MevoSettings) {
        self.settings = settings
        wantsConnection = true
        notice = nil
        // Between hits nobody touches the screen, and a sleeping phone drops
        // the connection.
        UIApplication.shared.isIdleTimerDisabled = true
        open()
    }

    func disconnect() {
        wantsConnection = false
        UIApplication.shared.isIdleTimerDisabled = false
        close()
        state = .disconnected
        note("Disconnected")
    }

    /// Applies changed settings, which the unit only takes at the start.
    func update(_ settings: MevoSettings) {
        guard settings != self.settings else { return }
        self.settings = settings
        if wantsConnection { open() }
    }

    /// iOS cuts the connection while the app is in the background.
    func appBecameActive() {
        if wantsConnection, link == nil { open() }
    }

    // MARK: - Link

    private func open() {
        close()
        state = .connecting
        note("Opening connection")
        openDeadline = now + 8

        let parameters = NWParameters.tcp
        // The Mevo+ network has no internet, so iOS would otherwise be
        // tempted to go looking for the unit over cellular.
        parameters.requiredInterfaceType = .wifi
        let link = NWConnection(host: Self.host, port: Self.port, using: parameters)
        self.link = link
        link.stateUpdateHandler = { [weak self, weak link] newState in
            MainActor.assumeIsolated {
                guard let self, let link, link === self.link else { return }
                self.linkChanged(to: newState)
            }
        }
        link.start(queue: .main)

        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        // .common keeps the unit answered while the hitter scrolls a list.
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func close() {
        timer?.invalidate()
        timer = nil
        link?.cancel()
        link = nil
        session = nil
        reconnectAt = nil
        status = MevoStatus()
    }

    private func linkChanged(to newState: NWConnection.State) {
        switch newState {
        case .ready:
            note("Connected, saying hello")
            session = MevoSession(settings: settings, now: now)
            receiveNext()
            flush()
        case .failed(let error):
            note("Link failed: \(error)")
            lost("The connection to the Mevo+ dropped.")
        case .waiting(let error):
            // Usually "not on that Wi-Fi yet" or Local Network permission.
            note("Waiting for the network: \(error)")
        default:
            break
        }
    }

    private func receiveNext() {
        guard let link else { return }
        link.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { [weak self, weak link] data, _, isDone, error in
            MainActor.assumeIsolated {
                guard let self, let link, link === self.link else { return }
                if let data, !data.isEmpty {
                    self.session?.receive([UInt8](data), now: self.now)
                    self.flush()
                }
                // Handling the data may have closed this link.
                guard link === self.link else { return }
                if isDone || error != nil {
                    self.lost("The Mevo+ closed the connection. Is the FS Golf app still open?")
                } else {
                    self.receiveNext()
                }
            }
        }
    }

    private func tick() {
        if let reconnectAt {
            if now >= reconnectAt { open() }
            return
        }
        guard session != nil else {
            if now > openDeadline {
                lost("Can't find the Mevo+. Check that this device is on the Mevo+ Wi-Fi network, and that Local Network is allowed for this app in Settings.")
            }
            return
        }
        session?.tick(now: now)
        flush()
    }

    private func flush() {
        guard let output = session?.drain() else { return }
        if !output.bytes.isEmpty {
            link?.send(content: Data(output.bytes), completion: .contentProcessed { _ in })
        }
        output.events.forEach(handle)
    }

    private func lost(_ reason: String) {
        close()
        state = .failed(reason)
        note(reason)
        guard wantsConnection else { return }
        // Keep trying, so walking back into range just works.
        reconnectAt = now + 4
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    // MARK: - Session events

    private func handle(_ event: MevoSession.Event) {
        switch event {
        case .phase(let phase):
            note("Phase: \(phase)")
            switch phase {
            case .greeting, .configuring, .arming: state = .preparing
            case .ready:    state = .ready
            case .tracking: state = .reading; notice = nil
            case .failed:   break
            }
        case .status(let status):
            self.status = status
        case .hit(let reading):
            note(String(format: "Hit: %.1f mph, launch %.1f, direction %.1f%@",
                        reading.ballSpeedMPH ?? 0, reading.verticalLaunchDeg ?? 0,
                        reading.horizontalLaunchDeg ?? 0, reading.isPreliminary ? " (quick read)" : ""))
            readings.send(reading)
        case .missedRead:
            notice = "The Mevo+ noticed a swing but couldn't follow the ball."
            note("Triggered, but no ball was tracked")
        case .failed(let reason):
            lost(reason)
        case .log(let line):
            note(line)
        }
    }

    private func note(_ line: String) {
        log.append("\(Date().formatted(date: .omitted, time: .standard))  \(line)")
        if log.count > 500 { log.removeFirst(log.count - 500) }
    }
}

extension MevoConnection.State {
    var label: String {
        switch self {
        case .disconnected: "Not connected"
        case .connecting:   "Looking for your Mevo+…"
        case .preparing:    "Getting the Mevo+ ready…"
        case .ready:        "Ready. Hit away!"
        case .reading:      "Reading your hit…"
        case .failed:       "Trying again…"
        }
    }

    var isLive: Bool { self == .ready || self == .reading }
    var isOff: Bool { self == .disconnected }

    var systemImage: String {
        switch self {
        case .ready, .reading:        "checkmark.circle.fill"
        case .connecting, .preparing: "wifi"
        case .failed:                 "exclamationmark.triangle.fill"
        case .disconnected:           "wifi.slash"
        }
    }
}
