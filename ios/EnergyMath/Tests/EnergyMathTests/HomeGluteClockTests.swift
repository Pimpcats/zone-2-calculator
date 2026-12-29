import Foundation
import XCTest
@testable import EnergyMath

final class HomeGluteClockTests: XCTestCase {
    private func session() -> GymDay {
        GymDay(date: Date(), week: 1, focus: .glutes, custom: .homeGlutes(cardioMinutes: 0))
    }

    func testTimedWorkoutHasNoExtraBreaksOrLogs() {
        var day = session()
        var clock = HomeGluteClock(day: day)
        XCTAssertEqual(clock.duration, 890)
        clock.advance(seconds: 79, day: &day)
        XCTAssertTrue(day.sets.isEmpty)
        XCTAssertEqual(clock.secondsLeft, 1)
        clock.advance(seconds: 1, day: &day)
        XCTAssertEqual(day.sets.first?.reps, 80)
        XCTAssertEqual(clock.secondsLeft, 10)
        XCTAssertEqual(clock.current?.isRest, true)
        clock.advance(seconds: 10, day: &day)
        XCTAssertEqual(clock.current?.slot, 1)
        clock.advance(seconds: 620, day: &day)
        XCTAssertEqual(clock.remaining, 180)
        XCTAssertEqual(clock.current?.move.id, "home.bridge")
        clock.advance(seconds: 179, day: &day)
        XCTAssertFalse(day.finished)
        clock.advance(seconds: 99, day: &day)
        XCTAssertTrue(day.finished)
        XCTAssertEqual(day.sets.map(\.reps), [80,80,90,90,80,90,90,60,60,60])
        XCTAssertEqual(clock.remaining, 0)
        XCTAssertNil(clock.current)
        XCTAssertNil(HomeGluteClock(day: day).current)
    }

    func testPauseInsidePulsesResumesRemainingWorkAndPreservesOtherRows() {
        var day = session()
        let sumo = day.moves[2]
        day.changeRow(GymDraft(reps: 63), move: sumo, slot: 0)
        day.toggleRow(sumo, slot: 0, previous: nil)
        var timer = HomeGluteClock(day: day)
        timer.advance(seconds: 51, day: &day)
        timer.savePartial(in: &day)
        var resumed = HomeGluteClock(day: day)
        XCTAssertEqual(resumed.current?.startSeconds, 51)
        XCTAssertEqual(resumed.secondsLeft, 29)
        XCTAssertEqual(resumed.remaining, 890 - 100 - 51)
        resumed.advance(seconds: 29, day: &day)
        XCTAssertEqual(day.entry(day.moves[0], slot: 0)?.reps, 80)
        resumed.advance(seconds: 990, day: &day)
        XCTAssertTrue(day.finished)
        XCTAssertEqual(day.entry(sumo, slot: 0)?.reps, 63)
        XCTAssertEqual(day.sets.count, 10)
    }

    func testLastOpenSetNeedsNoTrailingBreak() {
        var day = session()
        for move in day.moves {
            for slot in 0..<day.total(move) where slot != 0 || move.id != "home.side" {
                day.toggleRow(move, slot: slot, previous: nil)
            }
        }
        var timer = HomeGluteClock(day: day)
        XCTAssertEqual(timer.duration, 80)
        timer.advance(seconds: 80, day: &day)
        XCTAssertNil(timer.current)
        XCTAssertTrue(day.finished)
    }
}
