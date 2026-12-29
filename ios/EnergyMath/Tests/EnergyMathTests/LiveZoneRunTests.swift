import XCTest
@testable import EnergyMath

final class LiveZoneRunTests: XCTestCase {
    func testOnlyIntervalsWithinZoneCountAndReentryStartsOver() {
        var run = LiveZoneRun()
        var hr = HRAccumulator()
        hr.begin(at: 0)
        func sample(_ z: Int, _ t: Double) {
            run.observe(zone: z, at: t, credit: hr.add(bpm: 110 + z * 10, at: t))
        }
        sample(1, 1)
        sample(2, 2)
        XCTAssertEqual(run.zoneTwoSeconds, 0)
        sample(2, 2.5)
        sample(2, 4)
        XCTAssertEqual(run.zoneTwoSeconds, 2)
        sample(3, 5)
        XCTAssertEqual(run.zoneTwoSeconds, 0)
        sample(2, 6)
        sample(2, 7)
        XCTAssertEqual(run.zoneTwoSeconds, 1)
        sample(0, 8)
        sample(0, 9)
        XCTAssertEqual(run.seconds, 0)
    }

    func testSignalGapsAndInterruptionsClearOnlyTheLiveRun() {
        var run = LiveZoneRun()
        var hr = HRAccumulator()
        hr.begin(at: 0)
        func read(_ t: Double) {
            run.observe(zone: 2, at: t, credit: hr.add(bpm: 125, at: t))
        }
        read(1)
        read(4)
        XCTAssertEqual(run.zoneTwoSeconds, 3)
        XCTAssertFalse(run.isStale(at: 7))
        XCTAssertTrue(run.isStale(at: 7.1))
        read(8)
        XCTAssertEqual(run.zoneTwoSeconds, 0)
        XCTAssertEqual(hr.interpolatedSeconds, 4)
        read(9)
        XCTAssertEqual(run.zoneTwoSeconds, 1)
        read(45)
        XCTAssertEqual(run.zoneTwoSeconds, 0)
        read(46)
        run.interrupt()
        XCTAssertNil(run.zone)
        read(47)
        XCTAssertEqual(run.zoneTwoSeconds, 0)
        read(48)
        XCTAssertEqual(run.zoneTwoSeconds, 1)
        run.interrupt()
        hr.pause()
        hr.begin(at: 90)
        read(91)
        XCTAssertEqual(run.zoneTwoSeconds, 0)
        read(92)
        XCTAssertEqual(run.zoneTwoSeconds, 1)
        XCTAssertGreaterThan(hr.trackedSeconds, run.seconds)
    }
}
