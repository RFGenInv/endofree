import XCTest
@testable import SwingCore

final class BaseballTests: XCTestCase {
    private static let adult: HitterProfile = {
        var profile = HitterProfile()
        profile.level = .adult
        profile.fieldPreset = .mlb
        return profile
    }()

    private func reading(_ speed: Double, _ launch: Double, _ spray: Double = 0) -> LaunchMonitorReading {
        var reading = LaunchMonitorReading()
        reading.ballSpeedMPH = speed
        reading.verticalLaunchDeg = launch
        reading.horizontalLaunchDeg = spray
        return reading
    }

    private func swing(_ speed: Double, _ launch: Double, _ spray: Double = 0,
                       _ profile: HitterProfile = BaseballTests.adult) -> BaseballSwing {
        SwingBuilder.makeSwing(from: reading(speed, launch, spray), profile: profile)!
    }

    func testBallsLandOnTheSideTheyWereHit() {
        XCTAssertLessThan(swing(90, 20, -20).flight.landingX, -50)
        XCTAssertGreaterThan(swing(90, 20, 20).flight.landingX, 50)
        XCTAssertEqual(swing(90, 20, -20).field, .left)
    }

    func testDistancesAreInARealisticRange() {
        XCTAssertEqual(swing(100, 28).flight.carryFeet, 380, accuracy: 25)
        XCTAssertLessThan(swing(70, 15).flight.carryFeet, 230)
        XCTAssertLessThan(swing(60, -10).flight.carryFeet, 30)
    }

    func testThinAirCarriesFurther() {
        var denver = Self.adult
        denver.atmosphere.altitudeFeet = 5280
        XCTAssertGreaterThan(swing(100, 28, 0, denver).flight.carryFeet, swing(100, 28).flight.carryFeet + 15)
    }

    func testHomeRunsAndFouls() {
        XCTAssertTrue(swing(110, 28).flight.isHomeRun)
        XCTAssertFalse(swing(110, 5).flight.isHomeRun)
        XCTAssertTrue(swing(95, 25, 60).flight.isFoul)
        XCTAssertFalse(swing(110, 28, 60).flight.isHomeRun)
    }

    func testAnEightYearOldsHitsAreJudgedFairly() {
        let kid = HitterProfile()
        let solid = swing(52, 18, 0, kid)
        XCTAssertTrue(kid.level.isGreatHit(solid))
        XCTAssertFalse(HitterLevel.adult.isHardHit(solid))
        // Out of the infield, well short of a 200 ft fence.
        XCTAssertGreaterThan(solid.flight.carryFeet, 90)
        XCTAssertLessThan(solid.flight.carryFeet, 150)
        XCTAssertFalse(solid.flight.isHomeRun)
        XCTAssertEqual(SessionStats(swings: [solid, swing(35, 5, 0, kid)], level: kid.level).hardHitRate, 0.5)
    }

    func testChangingTheAimMovesBallsAlreadyHit() {
        var profile = HitterProfile()
        let original = swing(90, 20, -5, profile)
        profile.sprayOffsetDeg = 5
        let moved = SwingBuilder.recompute(original, profile: profile)
        XCTAssertEqual(moved.sprayAngleDeg, 0, accuracy: 0.001)
        XCTAssertEqual(moved.id, original.id)
        // Doing it twice must not add the offset twice.
        XCTAssertEqual(SwingBuilder.recompute(moved, profile: profile), moved)
    }

    func testAimDoesNotBendATypedInDirection() {
        var profile = HitterProfile()
        profile.sprayOffsetDeg = 10
        let typed = SwingBuilder.makeSwing(from: reading(90, 20, 3), profile: profile, source: .manual)
        XCTAssertEqual(typed?.sprayAngleDeg, 3)
    }

    func testImpossibleSpinIsIgnored() {
        var golfy = reading(90, 20)
        golfy.spinRateRPM = 9000
        XCTAssertNil(SwingBuilder.makeSwing(from: golfy, profile: HitterProfile())?.backspinRPM)
    }

    func testSessionsSurviveSavingAndLoading() throws {
        let session = Session(name: "Tee work", swings: [swing(90, 20, -5)])
        let data = try JSONEncoder().encode([session])
        XCTAssertEqual(try JSONDecoder().decode([Session].self, from: data).first?.swings.count, 1)
        let profile = try JSONEncoder().encode(HitterProfile())
        XCTAssertEqual(try JSONDecoder().decode(HitterProfile.self, from: profile), HitterProfile())
    }
}
