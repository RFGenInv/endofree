import XCTest
@testable import SwingCore

final class MevoTests: XCTestCase {
    private let fullShot: [(UInt8, [UInt8])] = [
        (MevoType.earlyResult, Fixtures.earlyResult), (MevoType.fullResult, Fixtures.fullResult),
        (MevoType.clubResult, Fixtures.clubResult), (MevoType.spinResult, Fixtures.spinResult)
    ]

    private func connected(_ change: (inout FakeMevo) -> Void = { _ in }) -> FakeMevo {
        var mevo = FakeMevo()
        change(&mevo)
        mevo.run(seconds: 1)
        return mevo
    }

    // MARK: Wire format

    func testKnownFrameEncodesAndDecodes() {
        let frame = MevoFrame(dest: .dsp, type: 0xAA, payload: [1, 1])
        let wire: [UInt8] = [0xF0, 0x40, 0x10, 0xAA, 0x01, 0x01, 0x00, 0xFC, 0xF1]
        XCTAssertEqual(frame.encoded(), wire)
        XCTAssertEqual(MevoFrame(wire: wire), frame)
    }

    func testReservedBytesSurviveARoundTrip() {
        let frame = MevoFrame(dest: .avr, type: 1, payload: [0xF0, 0xF1, 0xFD, 0xFA, 0])
        XCTAssertEqual(MevoFrame(wire: frame.encoded()), frame)
    }

    func testDamagedFramesAreRejectedNotCrashes() {
        let good = MevoFrame(dest: .avr, type: 0xD4, payload: Fixtures.fullResult).encoded()
        for index in 1..<(good.count - 1) {
            var bad = good
            bad[index] ^= 0x01
            _ = MevoFrame(wire: bad)
            XCTAssertNil(MevoFrame(wire: Array(good[..<index])))
        }
        var corrupt = good
        corrupt[20] ^= 0x01
        XCTAssertNil(MevoFrame(wire: corrupt))
    }

    func testFloat40() {
        XCTAssertEqual([UInt8].float40(1), [0x00, 0x01, 0x40, 0x00, 0x00])
        XCTAssertEqual([UInt8].float40(100), [0x00, 0x07, 0x64, 0x00, 0x00])
        for value in [0.0381, 0.8, -1, 12.5, -2.3, 999.999] {
            XCTAssertEqual([UInt8].float40(value).float40(at: 0)!, value, accuracy: abs(value) * 1e-6)
        }
    }

    // MARK: Connecting

    func testConnectsConfiguresAndArms() {
        var settings = MevoSettings()
        settings.distanceToBallFeet = 9
        settings.surfaceHeightInches = 4
        var mevo = FakeMevo(settings: settings)
        mevo.run(seconds: 1)
        XCTAssertEqual(mevo.phase, .ready)
        XCTAssertTrue(mevo.received.contains(MevoFrame(dest: .avr, type: 0xA5, payload: [2, 0, 9])))
        // 9 ft = 2743 mm = 0x0AB7, 4 in = 102 mm = 0x66
        XCTAssertTrue(mevo.received.contains(
            MevoFrame(dest: .avr, type: 0xA4, payload: [6, 0x0A, 0xB7, 0, 0x66, 0, 0])))
        XCTAssertTrue(mevo.events.contains(.status(
            MevoStatus(batteryPercent: 87, isCharging: false, tiltDeg: 12.5, rollDeg: -0.5))))
    }

    func testOpenFieldUsesFullFlightMode() {
        var mevo = FakeMevo(settings: MevoSettings(space: .openField))
        mevo.run(seconds: 1)
        XCTAssertTrue(mevo.received.contains(MevoFrame(dest: .avr, type: 0xA5, payload: [2, 0, 8])))
    }

    func testWorksWhenBytesArriveOneAtATime() {
        XCTAssertEqual(connected { $0.chunkSize = 1 }.phase, .ready)
    }

    func testKeepsAskingWhileTheUnitRefusesToArm() {
        var mevo = connected { $0.armRefusals = 40 }
        XCTAssertEqual(mevo.phase, .arming)
        mevo.run(seconds: 30)
        XCTAssertEqual(mevo.phase, .ready)
    }

    func testStandsDownAUnitLeftArmed() {
        XCTAssertEqual(connected { $0.dspState = 6 }.phase, .ready)
    }

    func testCarriesOnWithoutTheCamera() {
        var mevo = connected { $0.ignoredTypes = [MevoType.cameraConfig] }
        mevo.run(seconds: 10)
        XCTAssertEqual(mevo.phase, .ready)
    }

    func testReportsASilentUnit() {
        var mevo = connected { $0.isSilent = true }
        mevo.run(seconds: 20)
        XCTAssertEqual(mevo.events.last, .failed("The Mevo+ stopped responding."))
    }

    func testNoticesTheUnitGoingAwayWhileReady() {
        var mevo = connected()
        mevo.isSilent = true
        mevo.run(seconds: 20)
        XCTAssertEqual(mevo.phase, .failed)
    }

    func testTurnsDownOtherFlightScopeModels() {
        XCTAssertEqual(connected { $0.modelText = "1.00 FS X2" }.phase, .failed)
    }

    // MARK: Hits

    func testReportsEachHitOnceAndRearms() throws {
        var mevo = connected()
        for _ in 0..<3 {
            mevo.hit(fullShot)
            mevo.run(seconds: 2)
            XCTAssertEqual(mevo.phase, .ready)
        }
        XCTAssertEqual(mevo.hits.count, 3)
        let hit = try XCTUnwrap(mevo.hits.first)
        XCTAssertEqual(hit.ballSpeedMPH!, 35.368 * 2.23694, accuracy: 0.01)
        // The unit says 8.1 degrees LEFT as a positive number.
        XCTAssertEqual(hit.horizontalLaunchDeg!, -8.141, accuracy: 0.001)
        XCTAssertEqual(hit.clubSpeedMPH!, 27.79 * 2.23694, accuracy: 0.01)
        XCTAssertFalse(hit.isPreliminary)
    }

    func testMeasuredSpinKeepsItsDirection() {
        var shot = MevoShot()
        var spin = Fixtures.spinResult
        spin[125] &= ~0x04
        shot.absorb(MevoFrame(dest: .app, src: .avr, type: 0xD4, payload: Fixtures.fullResult))
        shot.absorb(MevoFrame(dest: .app, src: .avr, type: 0xEF, payload: spin))
        // Backspin 7127, sidespin -652, which on this unit curves right.
        XCTAssertGreaterThan(shot.reading!.spinAxisDeg!, 0)
        spin[125] |= 0x04
        shot.absorb(MevoFrame(dest: .app, src: .avr, type: 0xEF, payload: spin))
        XCTAssertNil(shot.reading!.spinRateRPM)
    }

    func testNetStoppedBallStillCounts() throws {
        var mevo = connected()
        mevo.hit([(MevoType.earlyResult, Fixtures.earlyResult)])
        mevo.run(seconds: 2)
        let hit = try XCTUnwrap(mevo.hits.first)
        XCTAssertEqual(hit.ballSpeedMPH!, 35.368 * 2.23694, accuracy: 0.01)
        XCTAssertTrue(hit.isPreliminary)
    }

    func testMissedReadIsReportedNotInvented() {
        var mevo = connected()
        mevo.hit([(MevoType.earlyResult, Fixtures.noReadEarlyResult)])
        mevo.run(seconds: 2)
        XCTAssertTrue(mevo.hits.isEmpty)
        XCTAssertTrue(mevo.events.contains(.missedRead))
        XCTAssertEqual(mevo.phase, .ready)
    }

    func testRecoversWhenTheUnitNeverSaysIdle() {
        var mevo = connected()
        mevo.hit(fullShot, sendsIdle: false)
        mevo.run(seconds: 10)
        XCTAssertEqual(mevo.hits.count, 1)
        XCTAssertEqual(mevo.phase, .ready)
    }

    func testRecoversWhenRearmingIsRefused() {
        var mevo = connected()
        mevo.armRefusals = 3
        mevo.hit(fullShot)
        mevo.run(seconds: 5)
        XCTAssertEqual(mevo.phase, .ready)
    }

    func testLogNeverRepeatsMessageContents() {
        let mevo = connected { $0.modelText = "SECRET-SERIAL" }
        XCTAssertFalse("\(mevo.events)".contains("SECRET-SERIAL"))
    }
}
