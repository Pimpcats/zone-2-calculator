import XCTest
@testable import EnergyMath

final class HeartZonesTests: XCTestCase {
    // Polar Team Pro heart-rate zone table, 190 BPM example, both endpoints included.
    func testPolarReferenceAndBluetoothSamples() {
        let s = HeartZones(maxHR: 190)
        XCTAssertEqual(s.label(2), "114–133")
        XCTAssertEqual([113,114,133,134].map { s.classify($0) }, [1,2,2,3])
        // polarofficial/polar-ble-sdk BleHrClientTest, UINT8 and UINT16 vectors.
        XCTAssertEqual(HeartPacket.decode([0,0x7f])?.bpm, 127)
        XCTAssertNil(HeartPacket.decode([1,0x80,0x80])) // 32896 isn't a plausible pulse
    }

    func testMaxReserveAndAdaptive() {
        let age31 = HeartZones(maxHR: 189)
        XCTAssertEqual(age31.label(2), "113–132")
        XCTAssertEqual(age31.classify(132), 2)
        XCTAssertEqual(HeartZones(maxHR: 180).upper(2), 126)
        let reserve = HeartZones(maxHR: 189, resting: 70)
        XCTAssertEqual(reserve.label(2), "141–153")
        XCTAssertEqual(reserve.classify(148), 2)
        XCTAssertEqual(HeartZones(maxHR: 190, resting: 70).label(2), "142–154")
        XCTAssertEqual(HeartZones(maxHR: 189, resting: 200), age31)
        let adaptive = HeartZones(maxHR: 180, adaptive: 137)
        XCTAssertEqual(adaptive.upper(2), 137)
        XCTAssertEqual(adaptive.classify(138), 3)
    }

    func testGraphLabelsAndZonesAgreeForEveryBPM() {
        for scale in [HeartZones(maxHR: 189), HeartZones(maxHR: 189, resting: 70),
                      HeartZones(maxHR: 180, manual: 125...140, adaptive: 155),
                      HeartZones(maxHR: 170, manual: 97...155), HeartZones(maxHR: 190, adaptive: 151)] {
            for bpm in 25...250 {
                let z = scale.classify(bpm)
                XCTAssertTrue(bpm >= scale.lower(z))
                if z < 5 { XCTAssertTrue(bpm <= scale.upper(z)) }
                XCTAssertEqual(Int(scale.graphPosition(bpm).rounded(.up)), z)
                XCTAssertEqual(z == 2, (scale.lower(2)...scale.upper(2)).contains(bpm))
            }
        }
    }

    func testManualBandOneHour() {
        var ledger = ZoneLedger()
        var hr = HRAccumulator()
        let scale = HeartZones(maxHR: 180, manual: 125...140, adaptive: 145)
        hr.begin(at: 0)
        for i in 0...3600 {
            let bpm = 125 + i % 16
            let t = Double(i)
            ledger.observe(bpm, at: t, scale: scale, credit: hr.add(bpm: bpm, at: t))
        }
        XCTAssertEqual(ledger.totals[2], 3600)
        XCTAssertEqual(ledger.run.zoneTwoSeconds, 3600)
        XCTAssertEqual(scale.classify(141), 3)
    }

    func testDropoutsReentryAndScaleChange() {
        var ledger = ZoneLedger()
        var hr = HRAccumulator()
        var scale = HeartZones(maxHR: 189)
        hr.begin(at: 0)
        func read(_ time: Double, _ bpm: Int) {
            ledger.observe(bpm, at: time, scale: scale, credit: hr.add(bpm: bpm, at: time))
        }
        read(1,150)
        read(21,115)
        XCTAssertEqual(hr.interpolatedSeconds, 20)
        XCTAssertEqual(ledger.totals[2], 0)
        read(22,115)
        XCTAssertEqual(ledger.run.zoneTwoSeconds, 1)
        ledger.interrupt()
        read(23,115)
        XCTAssertEqual(ledger.totals[2], 1)
        read(24,140)
        XCTAssertEqual(ledger.totals[2], 1.5)
        scale = HeartZones(maxHR: 189, manual: 125...140)
        read(25,140)
        XCTAssertTrue(ledger.changedScale)
        XCTAssertEqual(ledger.totals[2], 1.5)
        XCTAssertEqual(ledger.run.zoneTwoSeconds, 0)
        read(26,140)
        XCTAssertEqual(ledger.totals[2], 2.5)
    }

    func testDailyMeanExcludesUntrackedExercise() {
        XCTAssertEqual(HeartSummary.average([(0,1800), (140,60), (120,180)]), 125)
        XCTAssertEqual(HeartSummary.average([(0,60), (130,0)]), 0)
    }

    func testRestingDays() {
        let day = Date(timeIntervalSince1970: 1700000000)
        let yesterday = day.addingTimeInterval(-86400)
        XCTAssertNil(RestingBaseline([(day,60),(day,65),(yesterday,70)]).average)
        XCTAssertEqual(RestingBaseline([(day,60),(day,65),(yesterday,70),(day.addingTimeInterval(-172800),62)]).average,64)
    }

    func testRRNeedsTwoMinutesAndResetsAfterGap() {
        var rr = RRWindow()
        for i in 0..<119 { _ = rr.append([500,500], at: Double(i)) }
        XCTAssertFalse(rr.ready)
        _ = rr.append([500,500], at: 119)
        XCTAssertTrue(rr.due(at: 119))
        XCTAssertFalse(rr.due(at: 120))
        XCTAssertTrue(rr.append([500], at: 124))
        XCTAssertFalse(rr.ready)
    }
}
