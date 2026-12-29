import Foundation

enum MevoType {
    static let configQuery: UInt8 = 0x21, avrConfigQuery: UInt8 = 0x23, dspQuery: UInt8 = 0x48
    static let deviceInfoRequest: UInt8 = 0x67, shotDataAck: UInt8 = 0x69, shotResultRequest: UInt8 = 0x6D
    static let cameraState: UInt8 = 0x81, cameraConfig: UInt8 = 0x82, cameraConfigRequest: UInt8 = 0x83
    static let refused: UInt8 = 0x94, acknowledged: UInt8 = 0x95
    static let timeSync: UInt8 = 0x9B, configResponse: UInt8 = 0xA0, avrConfigResponse: UInt8 = 0xA2
    static let radarCalibration: UInt8 = 0xA4, modeSet: UInt8 = 0xA5
    static let status: UInt8 = 0xAA, arm: UInt8 = 0xB0, modeReset: UInt8 = 0xB1
    static let paramRead: UInt8 = 0xBE, paramValue: UInt8 = 0xBF
    static let dspQueryResponse: UInt8 = 0xC8
    static let calParamRequest: UInt8 = 0xD0, calParamResponse: UInt8 = 0xD1
    static let calDataRequest: UInt8 = 0xD2, calDataResponse: UInt8 = 0xD3
    static let networkConfig: UInt8 = 0xDE, productInfo: UInt8 = 0xFD
    static let text: UInt8 = 0xE3, shotText: UInt8 = 0xE5, deviceInfo: UInt8 = 0xE7
    static let fullResult: UInt8 = 0xD4, earlyResult: UInt8 = 0xE8
    static let clubResult: UInt8 = 0xED, spinResult: UInt8 = 0xEF
}

struct MevoStatus: Equatable {
    var batteryPercent: Int?
    var isCharging: Bool?
    var tiltDeg: Double?
    var rollDeg: Double?
}

/// Runs one conversation with a Mevo+: say hello, configure, arm, then report
/// each hit and re-arm.
///
/// Deliberately knows nothing about networking or clocks. Bytes and the
/// current time go in; bytes to send and events come out. That is what lets
/// the whole conversation be tested without a radar in the room.
struct MevoSession {
    enum Phase: Equatable { case greeting, configuring, arming, ready, tracking, failed }

    enum Event: Equatable {
        case phase(Phase)
        case status(MevoStatus)
        case hit(LaunchMonitorReading)
        /// The radar triggered but did not track a ball.
        case missedRead
        case failed(String)
        /// For the troubleshooting log. Never contains message contents that
        /// could identify the unit or its Wi-Fi network.
        case log(String)
    }

    private(set) var phase: Phase = .greeting
    private(set) var outbox: [UInt8] = []
    private(set) var events: [Event] = []

    private let settings: MevoSettings
    private var splitter = MevoFrameSplitter()
    private var script: [Step] = []
    private var stepDeadline: TimeInterval?
    private var resendAt: TimeInterval?
    private var retryArmAt: TimeInterval?
    private var phaseDeadline: TimeInterval = 0
    private var lastReceived: TimeInterval
    private var status = MevoStatus()
    /// Left armed by an earlier connection, so it must stand down first.
    private var wasLeftArmed = false

    // Arming
    private enum ArmStage { case dspStatus, avrStatus, armAck, cameraAndArmed }
    private var armStage = ArmStage.dspStatus
    private var sawCameraStatus = false
    private var sawArmed = false

    // Shots
    private enum ShotStage { case tracking, draining, finalResult, rearmAck, rearmed }
    private var shotStage = ShotStage.tracking
    private var shot = MevoShot()
    private var shotReported = false
    private var shotDeadline: TimeInterval?
    private var nextPoll: TimeInterval = .infinity

    // MARK: - Interface

    init(settings: MevoSettings, now: TimeInterval) {
        self.settings = settings
        lastReceived = now
        phaseDeadline = now + 60
        script = Self.greeting(epoch: UInt32(clamping: Int(Date().timeIntervalSince1970)))
        startStep(now: now)
        events.append(.phase(.greeting))
    }

    /// Hands over everything waiting to be sent and reported.
    mutating func drain() -> (bytes: [UInt8], events: [Event]) {
        defer { outbox.removeAll(); events.removeAll() }
        return (outbox, events)
    }

    mutating func receive(_ bytes: [UInt8], now: TimeInterval) {
        guard phase != .failed else { return }
        lastReceived = now
        for wire in splitter.feed(bytes) {
            guard let frame = MevoFrame(wire: wire) else {
                events.append(.log("Ignored a damaged message (\(wire.count) bytes)"))
                continue
            }
            handle(frame, now: now)
            if phase == .failed { return }
        }
    }

    /// Call a few times a second; drives every timeout and the keep-alive.
    mutating func tick(now: TimeInterval) {
        guard phase != .failed else { return }
        if now - lastReceived > 15 { return fail("The Mevo+ stopped responding.") }
        if now > phaseDeadline {
            switch phase {
            case .greeting, .configuring:
                return fail("The Mevo+ didn't finish connecting (step \(script.first?.name ?? "?")).")
            case .arming:
                return fail("The Mevo+ wouldn't get ready to read hits.")
            case .tracking:
                return fail("The Mevo+ got stuck after a hit.")
            case .ready, .failed:
                break
            }
        }
        if let deadline = stepDeadline, now >= deadline {
            events.append(.log("No answer to \(script.first?.name ?? "?"), continuing"))
            finishStep(now: now)
        }
        if let at = resendAt, now >= at, let step = script.first {
            send(step.request)
            resendAt = now + 1
        }
        if let at = retryArmAt, now >= at { beginArmAttempt() }
        if phase == .tracking { tickShot(now: now) }
        if phase == .ready, now >= nextPoll {
            poll(.dsp); poll(.avr); poll(.camera)
            nextPoll = now + 1
        }
    }

    // MARK: - Scripted request/reply steps

    private struct Step {
        var name: String
        var request: MevoFrame
        var reply: UInt8
        /// Give up and carry on after this long; nil means it must answer.
        var optionalAfter: TimeInterval?
        /// Ask again every second (a unit that is still booting stays silent).
        var resends = false
    }

    private static func ask(_ bus: MevoBus, _ type: UInt8, _ payload: [UInt8] = [],
                            reply: UInt8, optionalAfter: TimeInterval? = nil,
                            resends: Bool = false) -> Step {
        Step(name: String(format: "%02X→%02X", type, bus.rawValue),
             request: MevoFrame(dest: bus, type: type, payload: payload),
             reply: reply, optionalAfter: optionalAfter, resends: resends)
    }

    private static func readParam(_ bus: MevoBus, _ id: UInt8) -> Step {
        ask(bus, MevoType.paramRead, [0x03, 0x00, 0x00, id], reply: MevoType.paramValue)
    }

    private static let statusRequest: [UInt8] = [0x01, 0x01]
    private static let cameraStatusRequest: [UInt8] = [0x01, 0x03]

    /// The order the unit expects at the start of a connection.
    private static func greeting(epoch: UInt32) -> [Step] {
        typealias T = MevoType
        let time: [UInt8] = [0x08, 0x00, UInt8(epoch >> 24 & 0xFF), UInt8(epoch >> 16 & 0xFF),
                             UInt8(epoch >> 8 & 0xFF), UInt8(epoch & 0xFF), 0x00, 0x00, 0x01]
        let dsp = [
            ask(.dsp, T.status, statusRequest, reply: T.status),
            ask(.dsp, T.dspQuery, reply: T.dspQueryResponse, optionalAfter: 2),
            ask(.dsp, T.deviceInfoRequest, reply: T.deviceInfo),
            ask(.dsp, T.productInfo, [0x01, 0x00], reply: T.productInfo),
            ask(.dsp, T.productInfo, [0x01, 0x08], reply: T.productInfo),
            ask(.dsp, T.productInfo, [0x01, 0x09], reply: T.productInfo),
            ask(.dsp, T.configQuery, reply: T.configResponse)
        ]
        let avr = [
            ask(.avr, T.status, statusRequest, reply: T.status, resends: true),
            ask(.avr, T.status, statusRequest, reply: T.status, resends: true),
            ask(.avr, T.deviceInfoRequest, reply: T.deviceInfo),
            ask(.avr, T.deviceInfoRequest, reply: T.deviceInfo),
            readParam(.avr, 0x0C), readParam(.avr, 0x0D),
            ask(.avr, T.configQuery, reply: T.configResponse),
            ask(.avr, T.calDataRequest, [0x09, 0, 0, 0x03, 0, 0, 0, 0, 0, 0xA5],
                reply: T.calDataResponse, optionalAfter: 2),
            ask(.avr, T.calParamRequest, [0x02, 0x00, 0x08], reply: T.calParamResponse, optionalAfter: 2),
            ask(.avr, T.avrConfigQuery, reply: T.avrConfigResponse),
            readParam(.avr, 0x64),
            ask(.avr, T.timeSync, time, reply: T.timeSync)
        ]
        let camera = [
            ask(.camera, T.status, cameraStatusRequest, reply: T.status),
            ask(.camera, T.deviceInfoRequest, reply: T.deviceInfo),
            readParam(.camera, 0x0A),
            ask(.camera, T.cameraConfigRequest, [0x02, 0x01, 0x05], reply: T.cameraConfig),
            ask(.camera, T.cameraConfigRequest, [0x02, 0x01, 0x05], reply: T.cameraConfig),
            ask(.camera, T.networkConfig, [0x01, 0x00], reply: T.networkConfig),
            ask(.camera, T.networkConfig, [0x01, 0x08], reply: T.networkConfig)
        ] + [0x01, 0x07, 0x08, 0x09, 0x06, 0x0B, 0x03, 0x04, 0x05].map { readParam(.camera, $0) }
        return dsp + avr + camera
    }

    private static func configuration(_ settings: MevoSettings) -> [Step] {
        typealias T = MevoType
        // Every write is followed by a "commit"; the first one opens the gate.
        let commit = ask(.avr, T.arm, [0x01, 0x00], reply: T.acknowledged)
        func write(_ payload: [UInt8]) -> [Step] {
            [ask(.avr, T.paramValue, payload, reply: T.acknowledged), commit]
        }
        let mode: [UInt8] = [0x02, 0x00, settings.space.detectionMode]
        let calibration: [UInt8] = [0x06] + .int16(settings.rangeMM) + [0x00, settings.surfaceHeightMM, 0x00, 0x00]
        let radar = [commit]
            + write([0x06, 0, 0, 0x06] + .int24(0))                       // standard ball, no metal dot
            + write([0x08, 0, 0, 0x0F] + .float40(0.8))                   // minimum tracked fraction
            + write([0x08, 0, 0, 0x26] + .float40(MevoSettings.ballCentreHeightMetres))
            + [ask(.avr, T.modeSet, mode, reply: T.modeSet), commit,
               ask(.avr, T.radarCalibration, calibration, reply: T.radarCalibration), commit]
        // The camera plays no part in reading a hit, so nothing here is fatal.
        let camera = [
            ask(.camera, T.cameraConfig, standardCamera, reply: T.acknowledged, optionalAfter: 8),
            ask(.camera, T.cameraConfigRequest, [0x02, 0x01, 0x05], reply: T.cameraConfig, optionalAfter: 8),
            ask(.camera, T.cameraState, [0x01, 0x03], reply: T.acknowledged, optionalAfter: 8),
            ask(.camera, T.paramValue, [0x06, 0, 0, 0x02] + .int24(0), reply: T.acknowledged, optionalAfter: 8)
        ]
        return radar + camera
    }

    /// 1024x768 at 20 fps; -1 marks options that are not set.
    private static let standardCamera: [UInt8] = {
        let unset: [UInt8] = .int16(-1)
        var p: [UInt8] = [0x33, 1]
        p += .int16(1024) + .int16(768) + .int16(0) + .int16(0)
        p += [80, 20, 1]
        p += .int16(1000) + .int16(4000)
        p += [0, 0] + .float40(0)
        p += unset + unset + unset + unset + unset
        p += [0] + unset + unset + unset + unset
        p += .float40(-1) + unset + unset
        return p
    }()

    private mutating func startStep(now: TimeInterval) {
        guard let step = script.first else { return }
        send(step.request)
        stepDeadline = step.optionalAfter.map { now + $0 }
        resendAt = step.resends ? now + 1 : nil
    }

    private mutating func finishStep(now: TimeInterval) {
        script.removeFirst()
        stepDeadline = nil
        resendAt = nil
        if !script.isEmpty { return startStep(now: now) }
        if phase == .greeting {
            enter(.configuring)
            phaseDeadline = now + 90
            script = Self.configuration(settings)
            if wasLeftArmed {
                script.insert(Self.ask(.avr, MevoType.arm, [0x01, 0x00],
                                       reply: MevoType.modeReset, optionalAfter: 3), at: 0)
            }
            startStep(now: now)
        } else if phase == .configuring {
            startArming(now: now)
        }
    }

    // MARK: - Incoming messages

    private mutating func handle(_ frame: MevoFrame, now: TimeInterval) {
        noteStatus(frame)
        switch phase {
        case .greeting, .configuring: handleScript(frame, now: now)
        case .arming:                 handleArming(frame, now: now)
        case .ready, .tracking:       handleShot(frame, now: now)
        case .failed:                 break
        }
    }

    private mutating func handleScript(_ frame: MevoFrame, now: TimeInterval) {
        guard let step = script.first, frame.src == step.request.dest else { return }
        if frame.type == MevoType.deviceInfo, frame.src == .dsp {
            let text = String(decoding: frame.payload.filter { $0 >= 0x20 && $0 < 0x7F }, as: UTF8.self)
            if text.contains("FS Xi") || text.contains("FS X2") {
                return fail("This FlightScope isn't a Mevo+, and the app only supports the Mevo+.")
            }
        }
        if frame.type == step.reply { return finishStep(now: now) }
        // A refusal names the request it answers, without the reply bit.
        if frame.type == MevoType.refused, frame.payload.count >= 3,
           frame.payload[2] == step.request.type & 0x7F {
            // Reading or writing one setting is never worth failing over; a
            // status poll refused by a unit still starting up is asked again.
            if step.resends { return }
            events.append(.log("Mevo+ refused \(step.name), continuing"))
            finishStep(now: now)
        }
    }

    private mutating func noteStatus(_ frame: MevoFrame) {
        guard frame.type == MevoType.status else { return }
        let before = status
        let p = frame.payload
        if frame.src == .dsp, phase == .greeting, p.count >= 2 { wasLeftArmed = p[1] == 6 }
        if frame.src == .dsp, p.count >= 64, p[0] == 0x80 {
            status.batteryPercent = p.int16(at: 61).map { min(max($0 >> 8, 0), 100) }
            status.isCharging = p[63] != 0
        } else if frame.src == .avr, p.count >= 25 {
            status.tiltDeg = p.float40(at: 15)
            status.rollDeg = p.float40(at: 20)
        }
        if status != before { events.append(.status(status)) }
    }

    // MARK: - Arming

    private mutating func startArming(now: TimeInterval) {
        if phase != .arming { enter(.arming) }
        // After a full configuration the unit can refuse for about 30 s.
        phaseDeadline = now + 60
        beginArmAttempt()
    }

    private mutating func beginArmAttempt() {
        retryArmAt = nil
        armStage = .dspStatus
        sawCameraStatus = false
        sawArmed = false
        poll(.dsp)
    }

    private mutating func handleArming(_ frame: MevoFrame, now: TimeInterval) {
        guard retryArmAt == nil else { return }
        switch armStage {
        case .dspStatus:
            if frame.src == .dsp, frame.type == MevoType.status {
                armStage = .avrStatus
                poll(.avr)
            }
        case .avrStatus:
            if frame.src == .avr, frame.type == MevoType.status {
                armStage = .armAck
                sendArm()
            }
        case .armAck:
            guard frame.src == .avr else { return }
            if frame.type == MevoType.refused {
                retryArmAt = now + 0.5
            } else if frame.type == MevoType.acknowledged {
                armStage = .cameraAndArmed
                poll(.camera)
            }
        case .cameraAndArmed:
            // These two arrive in either order depending on firmware.
            if frame.src == .camera, frame.type == MevoType.status { sawCameraStatus = true }
            if Self.saysArmed(frame) { sawArmed = true }
            if sawCameraStatus && sawArmed { becomeReady(now: now) }
        }
    }

    private static func saysArmed(_ frame: MevoFrame) -> Bool {
        guard frame.type == MevoType.text else { return false }
        let text = String(decoding: frame.payload, as: UTF8.self)
        return text.contains("ARMED") && !text.contains("CANCELLED")
    }

    private mutating func becomeReady(now: TimeInterval) {
        phaseDeadline = .infinity
        nextPoll = now + 1
        enter(.ready)
    }

    // MARK: - Hits

    private mutating func handleShot(_ frame: MevoFrame, now: TimeInterval) {
        if frame.type == MevoType.shotText {
            let text = String(decoding: frame.payload, as: UTF8.self)
            if text.contains("BALL TRIGGER") {
                shot = MevoShot()
                shotReported = false
                shotStage = .tracking
                shotDeadline = nil
                phaseDeadline = now + 30
                enter(.tracking)
                return
            }
            guard phase == .tracking else { return }
            if text.contains("PROCESSED"), shotStage == .tracking {
                shotStage = .draining
                shotDeadline = now + 8
                send(MevoFrame(dest: .avr, type: MevoType.shotDataAck))
                send(MevoFrame(dest: .avr, type: MevoType.shotDataAck))
            } else if text.contains("IDLE"), shotStage == .draining {
                shotStage = .finalResult
                shotDeadline = now + 5
                send(MevoFrame(dest: .avr, type: MevoType.shotResultRequest))
            }
            return
        }
        guard phase == .tracking else { return }

        shot.absorb(frame)
        if shot.isComplete { reportShot() }

        switch shotStage {
        case .tracking, .draining:
            break
        case .finalResult:
            if frame.type == MevoType.clubResult { rearm(now: now) }
        case .rearmAck, .rearmed:
            guard frame.src == .avr else { return }
            if frame.type == MevoType.refused { return startArming(now: now) }
            if frame.type == MevoType.acknowledged { shotStage = .rearmed }
            if Self.saysArmed(frame) { becomeReady(now: now) }
        }
    }

    /// Some units skip the "IDLE" or final result, so never wait forever.
    private mutating func tickShot(now: TimeInterval) {
        guard let deadline = shotDeadline, now >= deadline else { return }
        if shotStage == .draining || shotStage == .finalResult { rearm(now: now) }
    }

    private mutating func rearm(now: TimeInterval) {
        reportShot()
        shotDeadline = nil
        shotStage = .rearmAck
        sendArm()
    }

    private mutating func reportShot() {
        guard !shotReported else { return }
        shotReported = true
        events.append(shot.reading.map(Event.hit) ?? .missedRead)
    }

    // MARK: - Helpers

    private mutating func send(_ frame: MevoFrame) { outbox += frame.encoded() }

    private mutating func sendArm() {
        send(MevoFrame(dest: .avr, type: MevoType.arm, payload: [0x01, 0x01]))
    }

    private mutating func poll(_ bus: MevoBus) {
        send(MevoFrame(dest: bus, type: MevoType.status,
                       payload: bus == .camera ? Self.cameraStatusRequest : Self.statusRequest))
    }

    private mutating func enter(_ next: Phase) {
        phase = next
        events.append(.phase(next))
    }

    private mutating func fail(_ reason: String) {
        enter(.failed)
        events.append(.failed(reason))
    }
}
