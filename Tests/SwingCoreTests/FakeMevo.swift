import Foundation
@testable import SwingCore

/// A pretend Mevo+ wired straight to a `MevoSession`, with its own clock.
struct FakeMevo {
    var session: MevoSession
    var now: TimeInterval = 0
    var events: [MevoSession.Event] = []
    var received: [MevoFrame] = []

    // Ways to misbehave.
    var armRefusals = 0
    var isSilent = false
    var ignoredTypes: Set<UInt8> = []
    var modelText = "1.00 M2"
    var dspState: UInt8 = 2
    /// Deliver bytes this many at a time, as a real network might.
    var chunkSize = Int.max

    private var splitter = MevoFrameSplitter()

    init(settings: MevoSettings = MevoSettings()) {
        session = MevoSession(settings: settings, now: 0)
    }

    var phase: MevoSession.Phase { session.phase }
    var hits: [LaunchMonitorReading] {
        events.compactMap { if case .hit(let reading) = $0 { reading } else { nil } }
    }

    /// Lets time pass, answering whatever the session sends.
    mutating func run(seconds: TimeInterval) {
        let end = now + seconds
        while now < end {
            pump()
            now += 0.1
            session.tick(now: now)
        }
        pump()
    }

    mutating func push(_ src: MevoBus, _ type: UInt8, _ payload: [UInt8]) {
        let wire = MevoFrame(dest: .app, src: src, type: type, payload: payload).encoded()
        var index = 0
        while index < wire.count {
            let end = min(wire.count, chunkSize == .max ? wire.count : index + chunkSize)
            session.receive(Array(wire[index..<end]), now: now)
            index = end
        }
    }

    mutating func hit(_ results: [(UInt8, [UInt8])], sendsIdle: Bool = true) {
        push(.avr, MevoType.shotText, Array("\u{1}BALL TRIGGER: 63 ms".utf8))
        for (type, payload) in results { push(.avr, type, payload) }
        push(.avr, MevoType.shotText, Array("\u{1}PROCESSED".utf8))
        pump()
        if sendsIdle { push(.avr, MevoType.shotText, Array("\u{1}IDLE".utf8)) }
        pump()
    }

    private mutating func pump() {
        while true {
            let (bytes, newEvents) = session.drain()
            events += newEvents
            if bytes.isEmpty { return }
            for wire in splitter.feed(bytes) {
                guard let frame = MevoFrame(wire: wire) else { continue }
                received.append(frame)
                if !isSilent && !ignoredTypes.contains(frame.type) { answer(frame) }
            }
        }
    }

    private mutating func answer(_ f: MevoFrame) {
        let bus = f.dest
        switch f.type {
        case MevoType.status:
            switch bus {
            case .dsp:
                var p = [UInt8](repeating: 0, count: 64)
                p[0] = 0x80; p[1] = dspState; p[61] = 87
                push(.dsp, f.type, p)
            case .avr:
                push(.avr, f.type, [UInt8](repeating: 0, count: 15) + .float40(12.5) + .float40(-0.5))
            default:
                push(bus, f.type, [0x01, 0x00])
            }
        case MevoType.dspQuery: push(bus, MevoType.dspQueryResponse, [0x02, 0x80, 0x0E])
        case MevoType.deviceInfoRequest:
            push(bus, MevoType.deviceInfo, [UInt8](repeating: 0, count: 28) + Array(modelText.utf8))
        case MevoType.configQuery: push(bus, MevoType.configResponse, [UInt8](repeating: 0, count: 69))
        case MevoType.avrConfigQuery: push(bus, MevoType.avrConfigResponse, [0x10, 1])
        case MevoType.calDataRequest: push(bus, MevoType.calDataResponse, [0])
        case MevoType.calParamRequest: push(bus, MevoType.calParamResponse, [0])
        case MevoType.paramRead: push(bus, MevoType.paramValue, [0x06, 0, 0, f.payload[3], 0, 0, 0])
        case MevoType.cameraConfigRequest: push(bus, MevoType.cameraConfig, [UInt8](repeating: 0, count: 52))
        case MevoType.productInfo, MevoType.timeSync, MevoType.modeSet, MevoType.radarCalibration,
             MevoType.networkConfig:
            push(bus, f.type, f.payload)
        case MevoType.shotResultRequest: push(bus, MevoType.clubResult, Fixtures.clubResult)
        case MevoType.arm where f.payload == [0x01, 0x01]:
            if armRefusals > 0 {
                armRefusals -= 1
                push(bus, MevoType.refused, [0x02, 0x30, 0x30])
            } else {
                push(bus, MevoType.acknowledged, [0x02, 0x30, 0x30])
                push(bus, MevoType.text, Array("\n\rARMED\0".utf8))
            }
        case MevoType.arm:
            push(bus, MevoType.acknowledged, [0x02, 0x30, 0x30])
            if dspState == 6 {
                dspState = 2
                push(bus, MevoType.text, Array("  ARMED CANCELLED\0".utf8))
                push(bus, MevoType.modeReset, [0x02, 0, 0])
            }
        case MevoType.paramValue, MevoType.cameraConfig, MevoType.cameraState:
            push(bus, MevoType.acknowledged, [0x02, bus.rawValue, f.type & 0x7F])
        default:
            break
        }
    }
}
