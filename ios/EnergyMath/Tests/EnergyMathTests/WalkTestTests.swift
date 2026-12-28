import XCTest
@testable import EnergyMath

final class WalkTestTests: XCTestCase {
    func testWalkNeedsAStartAndCheckInForEveryStage() {
        XCTAssertEqual(WalkTest.stages.map { $0.mph }, [2, 2.5, 2.5, 2.5, 2.5, 2])
        XCTAssertEqual(WalkTest.stages.map { $0.grade }, [0, 0, 1, 2, 3, 0])

        var walk = WalkTest()
        for index in 0..<6 {
            let start = Double(index * 400)
            XCTAssertEqual(walk.index, index)
            XCTAssertFalse(walk.running)
            XCTAssertEqual(walk.remaining, 300)
            XCTAssertFalse(walk.complete)
            walk.resume(at: start)
            walk.tick(at: start + 299)
            XCTAssertEqual(walk.remaining, 1)
            walk.finishStage(speech: .comfortable, effort: 3)
            XCTAssertEqual(walk.results.count, index)

            // A late timer tick must never silently advance the treadmill instructions.
            walk.tick(at: start + 350)
            XCTAssertFalse(walk.running)
            XCTAssertEqual(walk.remaining, 0)
            XCTAssertEqual(walk.index, index)
            walk.finishStage(speech: .comfortable, effort: 3)
            XCTAssertEqual(walk.results.count, index + 1)
        }
        XCTAssertTrue(walk.complete)
        XCTAssertEqual(walk.results.map { $0.index }, [0, 1, 2, 3, 4, 5])
        XCTAssertEqual(walk.results.filter { $0.comfortable }.map { $0.index }, [1, 2, 3, 4])
        XCTAssertTrue(walk.results.allSatisfy { $0.bpm == nil })
    }

    func testOnlyFreshSecondsInFinalMinuteCount() {
        var walk = WalkTest()
        walk.resume(at: 100)
        walk.record(bpm: 200, at: 339.9)
        for second in 340..<369 {
            walk.record(bpm: 160, at: Double(second))
            walk.record(bpm: 100, at: Double(second) + 0.5)
        }
        walk.record(bpm: 0, at: 369)
        walk.record(bpm: -10, at: 370)
        XCTAssertNil(walk.averageBPM)
        walk.record(bpm: 130, at: 399.9)
        XCTAssertEqual(walk.averageBPM, 101)
        walk.record(bpm: 200, at: 400)
        walk.tick(at: 401)
        walk.finishStage(speech: .easy, effort: 2)
        XCTAssertEqual(walk.results.first?.bpm, 101)
        XCTAssertNil(walk.averageBPM)
    }

    func testPausingFreezesTimeAndIgnoresReadingsUntilResume() {
        var walk = WalkTest()
        walk.resume(at: 10)
        walk.pause(at: 250)
        walk.tick(at: 700)
        XCTAssertEqual(walk.remaining, 60)
        for second in 700..<740 {
            walk.record(bpm: 160, at: Double(second))
        }
        XCTAssertNil(walk.averageBPM)
        walk.resume(at: 750)
        for second in 750..<810 {
            walk.record(bpm: 110, at: Double(second))
        }
        walk.tick(at: 810)
        XCTAssertEqual(walk.remaining, 0)
        XCTAssertEqual(walk.averageBPM, 110)
    }

    func testComfortRequiresBothConversationalBreathingAndModerateEffort() {
        var walk = WalkTest()
        let checks: [(WalkSpeech, Int)] = [
            (.easy, 2), (.easy, 3), (.comfortable, 2), (.comfortable, 3), (.comfortable, 4)
        ]
        for (index, check) in checks.enumerated() {
            let start = Double(index * 300)
            walk.resume(at: start)
            walk.tick(at: start + 300)
            walk.finishStage(speech: check.0, effort: check.1)
        }
        XCTAssertEqual(walk.results.filter { $0.comfortable }.map { $0.index }, [3, 4])
    }

    func testDifficultSpeechOrHighEffortSkipsRemainingInclines() {
        let checks: [(WalkSpeech, Int)] = [(.difficult, 3), (.comfortable, 5)]
        for (speech, effort) in checks {
            var walk = WalkTest()
            walk.resume(at: 0)
            walk.tick(at: 300)
            walk.finishStage(speech: .easy, effort: 2)
            walk.resume(at: 300)
            walk.tick(at: 600)
            walk.finishStage(speech: speech, effort: effort)
            XCTAssertEqual(walk.results.last?.comfortable, false)
            XCTAssertEqual(walk.index, 5)
            XCTAssertFalse(walk.running)
            XCTAssertFalse(walk.complete)
            XCTAssertEqual(walk.remaining, 300)
        }
    }

    func testEarlyCoolDownDiscardsPartialStageAndItsSamples() {
        var walk = WalkTest()
        walk.resume(at: 0)
        for second in 240..<280 {
            walk.record(bpm: 120, at: Double(second))
        }
        XCTAssertEqual(walk.averageBPM, 120)
        walk.coolDown()
        XCTAssertEqual(walk.index, 5)
        XCTAssertFalse(walk.running)
        XCTAssertEqual(walk.remaining, 300)
        XCTAssertNil(walk.averageBPM)
        XCTAssertTrue(walk.results.isEmpty)
        walk.resume(at: 300)
        walk.tick(at: 600)
        walk.finishStage(speech: .easy, effort: 1)
        XCTAssertTrue(walk.complete)
        XCTAssertEqual(walk.results.map { $0.index }, [5])
    }

    func testHistoryRequiresSeparateDaysAndUsesTheSameSetting() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        func day(_ number: Int, _ steps: [Int], hour: Int = 0) -> WalkDay {
            WalkDay(date: Date(timeIntervalSince1970: Double(number * 86400 + hour * 3600)),
                    results: steps.map { WalkResult(index: $0, bpm: nil, speech: .comfortable, effort: 3) })
        }
        var history = WalkHistory()
        history.save(day(0, [0, 5]), calendar: calendar)
        XCTAssertTrue(history.days.isEmpty)
        history.save(day(1, [1]), calendar: calendar)
        history.save(day(1, [1, 2], hour: 8), calendar: calendar)
        history.save(day(2, [2, 3]), calendar: calendar)
        XCTAssertEqual(history.days.count, 2)
        XCTAssertNil(history.sharedSetting)
        history.save(day(3, [1, 2, 3]), calendar: calendar)
        XCTAssertEqual(history.sharedSetting, 2)
        XCTAssertEqual(history.days.first?.firstMatch?.index, 1)
        let data = try JSONEncoder().encode(history)
        let copy = try JSONDecoder().decode(WalkHistory.self, from: data)
        XCTAssertEqual(copy.sharedSetting, 2)
        history.save(day(4, [4]), calendar: calendar)
        XCTAssertEqual(history.days.count, 3)
        XCTAssertNil(history.sharedSetting)
        XCTAssertEqual(history.days.last?.date, day(2, []).date)
    }
}
