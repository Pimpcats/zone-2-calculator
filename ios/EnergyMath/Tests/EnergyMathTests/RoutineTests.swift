import Foundation
import XCTest
@testable import EnergyMath

final class RoutineTests: XCTestCase {
    private let cal: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        calendar.firstWeekday = 1 // Even with a Sunday-first calendar, the plan starts Monday.
        return calendar
    }()

    private func date(_ month: Int, _ day: Int, hour: Int = 12, year: Int = 2026) -> Date {
        cal.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    func testRoutineUsesTheExerciseOrderTargetsAndUnitsFromThePlan() {
        XCTAssertEqual(GymFocus.schedule, [.glutes, .upper, .glutes, .core, .glutes, .core, .rest])
        XCTAssertEqual(GymMove.lower.map(\.id), ["thrust", "press", "abduction", "curl"])
        XCTAssertEqual(GymFocus.light.moves.map(\.id), GymMove.lower.map(\.id))
        XCTAssertEqual(GymMove.upper.map(\.id), ["chest", "pull", "shoulders", "row"])
        XCTAssertEqual(GymMove.core.map(\.id), ["crunch", "bug", "plank"])
        XCTAssertEqual(GymMove.lower.map(\.reps), [8...12, 8...12, 12...15, 10...12])
        XCTAssertTrue(GymMove.upper.allSatisfy { $0.reps == 8...12 })
        XCTAssertEqual(GymMove.core.map(\.target), ["10–15 reps", "6 per side", "10–20 sec"])
        XCTAssertEqual(GymMove.core.map(\.usesLoad), [true, false, false])
        let moves = GymMove.lower + GymMove.upper + GymMove.core
        XCTAssertEqual(Set(moves.map(\.id)).count, 11)
        XCTAssertTrue(moves.allSatisfy { !$0.instruction.isEmpty && !$0.sensation.isEmpty })
    }

    func testFourWeeksOfSetsAndCardioKeepWednesdayAtHomeAndSundayFree() {
        let book = GymBook(anchor: date(6, 1))
        for week in 1...4 {
            let monday = (week - 1) * 7 + 1
            let days = (0..<7).map { book.day(date(6, monday + $0), cal) }
            XCTAssertEqual(days.map(\.focus), GymFocus.schedule)
            XCTAssertEqual(days.map(\.planned), week == 1 ? [4, 4, 10, 3, 4, 3, 0] : [7, 8, 10, 6, 7, 6, 0])
            XCTAssertEqual(GymMove.lower.map { days[0].total($0) }, week == 1 ? [1, 1, 1, 1] : [2, 2, 1, 2])
            XCTAssertTrue(days[2].plan.isOriginalHomeGlutes)
            XCTAssertEqual(days[2].moves.map { days[2].total($0) }, [2, 2, 1, 2, 3])
            let minutes = [15, 20, 25, 30][week - 1]
            XCTAssertEqual(days.map { $0.minutes(override: 0) }, [minutes, minutes, 0, minutes, minutes, minutes, 0])
            XCTAssertEqual(days.map { $0.minutes(override: 45) }, [45, 45, 0, 45, 45, 45, 0])
            XCTAssertEqual(days[0].minutes(override: 1), 5)
            XCTAssertEqual(days[0].minutes(override: 90), 60)
            XCTAssertTrue(days[6].pending.isEmpty)
            XCTAssertFalse(days[6].finished)
        }
    }

    func testWarmUpAndSetLimitsAllowOnlyPlannedWork() {
        var day = GymDay(date: date(6, 8), week: 2, focus: .glutes)
        let set = GymSet(move: "thrust", reps: 10, pounds: 32.5)
        day.append(set)
        XCTAssertTrue(day.sets.isEmpty)
        day.warm = true
        day.append(GymSet(move: "row", reps: 10, pounds: 20))
        day.append(GymSet(move: "thrust", reps: 0, pounds: 20))
        day.append(GymSet(move: "thrust", reps: -1, pounds: nil))
        XCTAssertTrue(day.sets.isEmpty)
        day.append(set)
        XCTAssertEqual(day.pending.first?.id, "thrust")
        day.append(set)
        day.append(set)
        XCTAssertEqual(day.sets, [set, set])
        XCTAssertEqual(day.pending.map(\.id), ["press", "abduction", "curl"])
        for move in day.pending {
            XCTAssertFalse(day.finished)
            let entry = GymSet(move: move.id, reps: move.reps.lowerBound, pounds: nil)
            for _ in 0...day.total(move) { day.append(entry) }
            XCTAssertEqual(day.count(move), day.total(move))
        }
        XCTAssertTrue(day.finished)
        XCTAssertEqual(day.sets.count, day.planned)
        day.append(set)
        XCTAssertEqual(day.sets.count, 7)
    }

    func testOptionalRestHasNoRequiredSetsOrCardio() {
        var book = GymBook(anchor: date(6, 1))
        var day = book.day(date(6, 5), cal)
        day.focus = .rest
        day.warm = true
        day.append(GymSet(move: "thrust", reps: 10, pounds: 30))
        book.save(day, cal)
        let saved = book.day(date(6, 5, hour: 22), cal)
        XCTAssertTrue(saved.sets.isEmpty)
        XCTAssertEqual(saved.planned, 0)
        XCTAssertFalse(saved.finished)
        XCTAssertEqual(saved.minutes(override: 30), 0)
        XCTAssertEqual(book.day(date(6, 12), cal).focus, .glutes)
    }

    func testSavingSameLocalDayReplacesItAndPreservesWeekOnReschedule() throws {
        var book = GymBook(anchor: date(6, 1))
        var original = book.day(date(6, 8, hour: 8), cal)
        original.warm = true
        book.save(original, cal)
        let entry = GymSet(move: "press", reps: 9, pounds: 52.5)
        var updated = GymDay(date: date(6, 8, hour: 21), week: original.week, focus: original.focus)
        updated.warm = true
        updated.append(entry)
        book.save(updated, cal)
        book.anchor = date(6, 8)
        let data = try JSONEncoder().encode(book)
        let restored = try JSONDecoder().decode(GymBook.self, from: data)
        let saved = restored.day(date(6, 8), cal)
        XCTAssertEqual(restored.days.count, 1)
        XCTAssertEqual(saved.week, 2)
        XCTAssertEqual(saved.planned, 7)
        XCTAssertEqual(saved.sets, [entry])
        XCTAssertTrue(saved.warm)
        let next = restored.day(date(6, 9), cal)
        XCTAssertEqual(next.week, 1)
        XCTAssertEqual(next.planned, 4)
        XCTAssertTrue(next.sets.isEmpty)
        XCTAssertFalse(next.warm)
    }

    func testLastSetUsesOnlyEarlierDaysAndMatchesTheMoveRegardlessOfSaveOrder() throws {
        var book = GymBook(anchor: date(6, 1))
        let thrust = try XCTUnwrap(GymMove.lower.first)
        let row = try XCTUnwrap(GymMove.upper.last)
        for number in [15, 12, 8] {
            var day = book.day(date(6, number, hour: 7), cal)
            day.warm = true
            day.append(GymSet(move: thrust.id, reps: 9, pounds: 10))
            day.append(GymSet(move: thrust.id, reps: 11, pounds: Double(number * 5)))
            book.save(day, cal)
        }
        XCTAssertNil(book.latest(thrust, before: date(6, 8, hour: 23), cal))
        XCTAssertNil(book.latest(row, before: date(6, 16), cal))
        XCTAssertEqual(book.latest(thrust, before: date(6, 15, hour: 20), cal),
                       GymSet(move: "thrust", reps: 11, pounds: 60))
        XCTAssertEqual(book.latest(thrust, before: date(6, 16), cal)?.pounds, 75)
    }

    func testMondayRolloverUsesLocalDatesAcrossBothClockChanges() {
        for (start, sunday, monday) in [(date(3, 4), date(3, 8, hour: 23), date(3, 9, hour: 0)),
                                         (date(10, 30), date(11, 1, hour: 23), date(11, 2, hour: 0))] {
            let book = GymBook(anchor: start)
            XCTAssertEqual(book.week(sunday, cal), 1)
            XCTAssertEqual(GymBook.weekday(sunday, cal), 6)
            XCTAssertEqual(GymBook.weekday(monday, cal), 0)
            XCTAssertEqual(book.week(monday, cal), 2)
            XCTAssertEqual(book.menuWeek(monday, cal), 2)
            XCTAssertEqual(book.day(monday, cal).focus, .glutes)
        }
    }

    func testTrainingStaysAtWeekFourWhileMealCycleRestartsAcrossNewYear() {
        let book = GymBook(anchor: date(12, 10))
        XCTAssertEqual(book.elapsedWeeks(date(11, 30), cal), 0)
        XCTAssertEqual(GymBook.monday(book.anchor, cal), date(12, 7, hour: 0))
        let sunday = date(1, 3, year: 2027)
        let monday = date(1, 4, year: 2027)
        XCTAssertEqual(book.menuWeek(sunday, cal), 4)
        XCTAssertEqual(book.menuWeek(monday, cal), 1)
        XCTAssertEqual(book.week(monday, cal), 4)
        XCTAssertEqual(book.day(monday, cal).planned, 7)
        XCTAssertEqual(book.day(monday, cal).minutes(override: 0), 30)
    }
}
