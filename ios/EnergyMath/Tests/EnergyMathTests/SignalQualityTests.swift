import XCTest
@testable import EnergyMath

final class SignalQualityTests: XCTestCase {
    func testStandardEightBitAndWidePackets() throws {
        XCTAssertEqual(HeartPacket.decode([0, 132])?.bpm, 132)
        let packet = try XCTUnwrap(HeartPacket.decode([0x1F, 140, 0, 0x65, 0x02, 0, 2, 0, 4]))
        XCTAssertEqual(packet.bpm, 140)
        XCTAssertEqual(packet.rr, [500.0, 1000.0])
        XCTAssertNil(HeartPacket.decode([1, 99, 1])) // high byte must be read
    }

    func testMalformedLostContactAndInvalidReadings() {
        let invalid: [[UInt8]] = [[], [0], [1, 80], [4, 80], [8, 80, 0],
                                  [16, 80], [16, 80, 2], [0, 0], [0, 255],
                                  [16, 0, 0, 0], [16, 0, 0, 2, 0, 0]]
        for input in invalid { XCTAssertNil(HeartPacket.decode(input)) }
        XCTAssertEqual(HeartPacket.decode([0x16, 0, 0, 2])?.bpm, 120)
    }

    func testSpikesAndConfirmedChanges() {
        var filter = HeartFilter()
        XCTAssertTrue(filter.accept(130, at: 0))
        XCTAssertFalse(filter.accept(200, at: 1))
        XCTAssertTrue(filter.accept(132, at: 2))
        XCTAssertFalse(filter.accept(45, at: 3))
        XCTAssertTrue(filter.accept(129, at: 4))
        XCTAssertFalse(filter.accept(160, at: 5))
        XCTAssertFalse(filter.accept(160, at: 5.01)) // a burst cannot confirm a jump
        XCTAssertTrue(filter.accept(162, at: 6))
        XCTAssertFalse(filter.accept(166, at: 5))
        XCTAssertFalse(filter.accept(999, at: 7))
        XCTAssertFalse(filter.accept(166, at: .nan))
        XCTAssertTrue(filter.accept(88, at: 30))
    }

    func testPeakRequiresTimeAndSurvivesAnInterruption() {
        var peak = SustainedPeak()
        for _ in 0..<50 { XCTAssertEqual(peak.add(140, at: 0), 0) }
        for second in 1...4 {
            XCTAssertEqual(peak.add(second == 3 ? 222 : 140, at: Double(second)), 0)
        }
        XCTAssertEqual(peak.add(140, at: 5.05), 140)
        peak.interrupt()
        for second in 6...9 { XCTAssertEqual(peak.add(180, at: Double(second)), 140) }
        XCTAssertEqual(peak.add(190, at: 20), 140)
        for second in 21...25 { peak.add(190, at: Double(second)) }
        XCTAssertEqual(peak.best, 190)
    }

    func testRestingExcludesSettlingAndIsolatedLowWithJitter() {
        var window = RestingWindow()
        for i in 0..<300 {
            let time = Double(i) + (i.isMultiple(of: 2) ? 0.42 : 0.57)
            let bpm = i < 60 ? 50 : (i == 126 ? 43 : 68)
            window.add(bpm, elapsed: time)
            window.add(49, elapsed: time + 0.01)
        }
        XCTAssertEqual(window.coveredSeconds, 300)
        XCTAssertEqual(window.best, 68)
        XCTAssertEqual(window.result, 68)
    }

    func testCleanMinuteAloneDoesNotGiveResult() {
        var window = RestingWindow()
        for i in 60..<120 { window.add(65, elapsed: Double(i)) }
        XCTAssertEqual(window.best, 65)
        XCTAssertNil(window.result)
        window.add(70, elapsed: .nan)
        window.add(70, elapsed: 300)
        XCTAssertEqual(window.coveredSeconds, 60)
    }

    func testNoStableWindowOrInadequateCoverage() {
        var unstable = RestingWindow()
        var sparse = RestingWindow()
        for i in 0..<300 {
            unstable.add(i.isMultiple(of: 2) ? 65 : 90, elapsed: Double(i))
            if i < 230 { sparse.add(65, elapsed: Double(i)) }
        }
        XCTAssertNil(unstable.result)
        XCTAssertEqual(sparse.coveredSeconds, 230)
        XCTAssertNil(sparse.result)
    }

    func testLowestStableMinuteWithOccasionalDropouts() {
        var window = RestingWindow()
        for i in 0..<300 where !i.isMultiple(of: 9) {
            window.add((120..<180).contains(i) ? 64 : 72, elapsed: Double(i))
        }
        XCTAssertEqual(window.result, 64)
    }
}
