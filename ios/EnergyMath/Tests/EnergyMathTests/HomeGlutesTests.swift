import Foundation
import XCTest
@testable import EnergyMath

final class HomeGlutesTests: XCTestCase {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }()

    // Noon UTC on Wednesday, January 3, 2001.
    private func wednesday(_ week: Int) -> Date {
        Date(timeIntervalSinceReferenceDate: Double(216_000 + week * 604_800))
    }

    private func roundTrip(_ book: GymBook) throws -> GymBook {
        try JSONDecoder().decode(GymBook.self, from: JSONEncoder().encode(book))
    }

    func testVideoTargetsAndCatalog() {
        let plan = GymPlan.homeGlutes(cardioMinutes: 25)
        XCTAssertTrue(plan.valid)
        XCTAssertTrue(plan.isOriginalHomeGlutes)
        XCTAssertEqual(plan.exercises.map(\.id), ["home.side", "home.kick", "home.sumo", "home.hydrant", "home.bridge"])
        XCTAssertEqual(plan.exercises.map(\.sets), [2, 2, 1, 2, 3])
        XCTAssertEqual(plan.exercises.compactMap(\.reps), [80, 90, 80, 90, 60])
        XCTAssertEqual(Set(GymMove.library.map(\.id)).count, GymMove.library.count)
        for target in plan.exercises {
            let move = target.move
            XCTAssertEqual(move.unit, "sec")
            XCTAssertTrue(move.isHomeGlute)
            XCTAssertFalse(move.usesLoad)
            XCTAssertNil(target.pounds)
            XCTAssertFalse(move.instruction.isEmpty)
            XCTAssertFalse(move.sensation.isEmpty)
            XCTAssertFalse(move.intervalCue?.isEmpty ?? true)
            XCTAssertEqual(move.sets(week: 1, light: false), target.sets)
            XCTAssertEqual(move.sets(week: 4, light: true), target.sets)
        }
        XCTAssertFalse(GymPlan.standard(.glutes, week: 2).isHomeGlutes)
        XCTAssertNil(GymMove.lower[0].videoURL)
        XCTAssertTrue(GymMove.lower[0].intervalSteps(slot: 0).isEmpty)
    }

    func testChapterLinksAndBothSides() {
        let moves = GymMove.homeGlutes
        XCTAssertEqual(moves.compactMap { $0.videoStart }, [29, 223, 439, 541, 757])
        XCTAssertEqual(GymMove.homeVideoURL.absoluteString, "https://www.youtube.com/watch?v=Ca0vcRmKToc")
        for (index, move) in moves.enumerated() {
            XCTAssertEqual(move.videoURL, move.videoURL(slot: 0))
            XCTAssertNil(move.videoStart(slot: -1))
            if [0, 1, 3].contains(index) {
                XCTAssertEqual(move.sideLabel(slot: 0), "Right")
                XCTAssertEqual(move.sideLabel(slot: 1), "Left")
                XCTAssertEqual(move.sideLabel(slot: 2), "Right")
            } else {
                XCTAssertNil(move.sideLabel(slot: 0))
            }
        }
        let starts = moves.flatMap { move in
            move.videoSets.indices.compactMap { move.videoURL(slot: $0)?.absoluteString }
        }
        let expected = [29, 121, 223, 326, 439, 541, 644, 757, 819, 881]
        XCTAssertEqual(starts, expected.map { "https://www.youtube.com/watch?v=Ca0vcRmKToc&t=\($0)s" })
        XCTAssertEqual(moves[4].intervalSteps(slot: 2).count, 2)
        XCTAssertNotEqual(moves[4].intervalSteps(slot: 2), moves[4].intervalSteps(slot: 0))
    }

    func testTimedSequenceCompletesTenRowsWithOnlyPrescribedBreaks() {
        let intervals = HomeGluteInterval.sequence
        let work = intervals.filter { !$0.isRest }
        XCTAssertEqual(work.count, 24)
        XCTAssertEqual(work.reduce(0) { $0 + $1.seconds }, 780)
        XCTAssertEqual(intervals.filter(\.isRest).map(\.seconds), [10, 20, 10, 20, 20, 10, 20])
        XCTAssertEqual(intervals.filter(\.completesSet).count, 10)
        XCTAssertEqual(intervals.suffix(6).map(\.slot), [0, 0, 1, 1, 2, 2])
        XCTAssertEqual(intervals.suffix(6).map(\.seconds), Array(repeating: 30, count: 6))
        var day = GymBook(anchor: wednesday(0)).day(wednesday(0), calendar)
        for (index, interval) in intervals.enumerated() {
            let move = interval.move
            if interval.isRest {
                XCTAssertFalse(interval.completesSet)
                XCTAssertNotNil(day.entry(move, slot: interval.slot))
            } else {
                XCTAssertEqual(day.firstOpen(move), interval.slot)
                let elapsed = day.rowDraft(move, slot: interval.slot, previous: nil).reps
                XCTAssertEqual(interval.startSeconds, elapsed)
                let draft = GymDraft(reps: elapsed + interval.seconds)
                day.changeRow(draft, move: move, slot: interval.slot)
                if interval.completesSet {
                    XCTAssertEqual(draft.reps, day.goal(move))
                    day.toggleRow(move, slot: interval.slot, previous: nil)
                }
            }
            if index > 0 {
                let prior = intervals[index - 1]
                XCTAssertEqual(interval.videoStart, prior.videoStart + prior.seconds + (prior.isRest ? 0 : 1))
            }
        }
        XCTAssertTrue(day.finished)
        XCTAssertTrue(day.sets.allSatisfy { $0.pounds == nil })
    }

    func testWeeklyVideoKeepsLegacyDaysAndHonorsExceptionsAndRepeats() throws {
        let legacy = #"{"anchor":216000,"days":[{"date":216000,"week":1,"focus":"Light glutes","warm":true,"sets":[{"move":"press","reps":8}],"drafts":{"thrust":{"reps":4,"load":""}}}]}"#
        var book = try JSONDecoder().decode(GymBook.self, from: Data(legacy.utf8))
        let saved = book.day(wednesday(0), calendar)
        XCTAssertEqual(saved.focus, .light)
        XCTAssertEqual(saved.sets.first?.move, "press")
        XCTAssertEqual(saved.drafts?["thrust"]?.reps, 4)
        for week in [1, 3, 4, 52] {
            let day = book.day(wednesday(week), calendar)
            XCTAssertTrue(day.plan.isOriginalHomeGlutes)
            XCTAssertEqual(day.minutes(override: 60), 0)
        }
        let rest = GymPlan.standard(.rest, week: 3)
        XCTAssertTrue(book.setPlan(rest, date: wednesday(2), repeatWeekly: false, stopRepeating: false, calendar: calendar))
        XCTAssertTrue(book.setPlan(rest, date: wednesday(4), repeatWeekly: true, stopRepeating: false, calendar: calendar))
        let after = try roundTrip(book)
        XCTAssertEqual(after.day(wednesday(2), calendar).plan, rest)
        XCTAssertTrue(after.day(wednesday(3), calendar).plan.isOriginalHomeGlutes)
        XCTAssertEqual(after.day(wednesday(5), calendar).plan, rest)
    }

    func testPartialProgressSurvivesRelaunchAndEditsWithoutOverwritingLaterRows() throws {
        let date = wednesday(0)
        var book = GymBook(anchor: date)
        var day = book.day(date, calendar)
        let first = day.moves[0]
        let bridge = day.moves[4]
        day.toggleRow(first, slot: 0, previous: nil)
        day.changeRow(GymDraft(reps: 23), move: first, slot: 1)
        day.changeRow(GymDraft(reps: 17), move: bridge, slot: 2)
        book.save(day, calendar)
        var saved = try roundTrip(book).day(date, calendar)
        XCTAssertEqual(saved.entry(first, slot: 0)?.reps, 80)
        XCTAssertEqual(saved.draft(first, previous: nil).reps, 23)
        XCTAssertEqual(saved.rowDraft(bridge, slot: 2, previous: nil).reps, 17)
        XCTAssertFalse(saved.apply(.standard(.light, week: 1)))
        var edit = saved.plan
        edit.title = "My Wednesday"
        edit.cardioMinutes = 20
        XCTAssertTrue(edit.isOriginalHomeGlutes)
        edit.exercises[4].sets = 2
        XCTAssertFalse(saved.apply(edit))
        edit.exercises[4].sets = 3
        edit.exercises[1].reps = 45
        XCTAssertTrue(saved.apply(edit))
        XCTAssertEqual(saved.minutes(override: 0), 20)
        XCTAssertTrue(edit.isHomeGlutes)
        XCTAssertFalse(edit.isOriginalHomeGlutes)
        edit.exercises[1].reps = nil
        XCTAssertTrue(edit.isOriginalHomeGlutes)
        edit.exercises.reverse()
        XCTAssertFalse(edit.isOriginalHomeGlutes)
        XCTAssertTrue(saved.apply(edit))
        XCTAssertEqual(saved.rowDraft(bridge, slot: 2, previous: nil).reps, 17)
        edit.exercises = day.plan.exercises + [LiftTarget(id: "plank")]
        XCTAssertTrue(edit.isHomeGlutes)
        XCTAssertFalse(edit.isOriginalHomeGlutes)
        edit.exercises.removeFirst()
        XCTAssertFalse(edit.isHomeGlutes)
    }
}
