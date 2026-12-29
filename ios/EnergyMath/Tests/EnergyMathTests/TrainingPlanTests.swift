import Foundation
import XCTest
@testable import EnergyMath

final class TrainingPlanTests: XCTestCase {
    private let calendar: Calendar = {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        return utc
    }()

    // Noon UTC on Monday, January 1, 2001, plus an offset in days.
    private func date(_ offset: Int = 0) -> Date {
        Date(timeIntervalSinceReferenceDate: Double(offset * 86400 + 43200))
    }

    private func roundTrip(_ book: GymBook) throws -> GymBook {
        try JSONDecoder().decode(GymBook.self, from: JSONEncoder().encode(book))
    }

    func testOriginalStoreSurvivesPlanEditAndRelaunch() throws {
        let original = #"{"anchor":43200,"days":[{"date":43200,"week":1,"focus":"Glutes","warm":true,"sets":[{"move":"press","reps":9,"pounds":42.5}]}]}"#
        var book = try JSONDecoder().decode(GymBook.self, from: Data(original.utf8))
        let day = book.day(date(), calendar)
        XCTAssertEqual(day.planned, 4)
        XCTAssertEqual(day.sets, [GymSet(move: "press", reps: 9, pounds: 42.5)])
        XCTAssertNil(day.custom)
        XCTAssertNil(day.drafts)
        XCTAssertNil(book.weekly)
        var plan = day.plan
        plan.title = "Friday routine on Monday"
        plan.exercises.reverse()
        XCTAssertTrue(book.setPlan(plan, date: date(), repeatWeekly: false, stopRepeating: false, calendar: calendar))
        let restored = try roundTrip(book)
        let saved = restored.day(date(), calendar)
        XCTAssertEqual(restored.days.count, 1)
        XCTAssertTrue(saved.warm)
        XCTAssertEqual(saved.sets, day.sets)
        XCTAssertEqual(saved.title, plan.title)
        XCTAssertEqual(saved.moves.map(\.id), ["curl", "abduction", "press", "thrust"])
        XCTAssertEqual(saved.pending.map(\.id), ["curl", "abduction", "thrust"])
    }

    func testRepMarksAndWeightAreIndependentAcrossExercisesAndRelaunch() throws {
        var book = GymBook(anchor: date())
        var day = book.day(date(7), calendar)
        let thrust = GymMove.lower[0]
        let press = GymMove.lower[1]
        var first = GymDraft(load: "32,5")
        XCTAssertNil(first.entry(for: thrust))
        for i in 1...8 { first.mark(i) }
        first.mark(7)
        day.editDraft(first, for: thrust)
        XCTAssertNil(day.drafts)
        day.warm = true
        day.editDraft(first, for: thrust)
        let second = GymDraft(reps: 4, load: "80")
        day.editDraft(second, for: press)
        book.save(day, calendar)
        var resumed = try roundTrip(book).day(date(7), calendar)
        XCTAssertEqual(resumed.draft(thrust, previous: nil), first)
        XCTAssertEqual(resumed.draft(press, previous: nil), second)
        XCTAssertTrue(resumed.sets.isEmpty)
        resumed.append(try XCTUnwrap(first.entry(for: thrust)))
        XCTAssertNil(resumed.drafts?[thrust.id])
        XCTAssertEqual(resumed.drafts?[press.id], second)
        var next = resumed.draft(thrust, previous: nil)
        XCTAssertEqual(next.reps, 0)
        XCTAssertEqual(next.pounds, 32.5)
        next.mark(10)
        next.load = "37.25"
        resumed.append(try XCTUnwrap(next.entry(for: thrust)))
        XCTAssertEqual(resumed.sets, [
            GymSet(move: "thrust", reps: 7, pounds: 32.5),
            GymSet(move: "thrust", reps: 10, pounds: 37.25)
        ])
        book.save(resumed, calendar)
        let latest = try roundTrip(book).latest(thrust, before: date(8), calendar)
        XCTAssertEqual(latest, resumed.sets.last)
    }

    func testSuggestedLoadCanBeOverriddenAndCleared() throws {
        let press = GymMove.lower[1]
        let old = GymSet(move: "press", reps: 10, pounds: 45)
        var day = GymDay(date: date(), week: 2, focus: .glutes, warm: true)
        XCTAssertEqual(day.draft(press, previous: old).pounds, 45)
        let light = GymDay(date: date(2), week: 2, focus: .light)
        XCTAssertNil(light.draft(press, previous: old).pounds)
        var plan = day.plan
        plan.exercises = [LiftTarget(id: "press", sets: 2, reps: 10, pounds: 50)]
        XCTAssertTrue(day.apply(plan))
        XCTAssertEqual(day.draft(press, previous: old).pounds, 50)
        let noWeight = GymDraft(reps: 10)
        day.append(try XCTUnwrap(noWeight.entry(for: press)))
        XCTAssertNil(day.draft(press, previous: old).pounds)
    }

    func testCustomLiftTimedHoldAndOptionalCardio() throws {
        var book = GymBook(anchor: date())
        var day = book.day(date(6), calendar)
        var plan = day.plan
        XCTAssertTrue(plan.exercises.isEmpty)
        plan.title = "  Sunday circuit  "
        plan.exercises = [
            LiftTarget(id: "custom.split", name: "Split squat", sets: 3, reps: 8, pounds: 12.5),
            LiftTarget(id: "plank", sets: 2, reps: 30),
            LiftTarget(id: "bug", reps: 9)
        ]
        plan.cardioMinutes = 35
        XCTAssertTrue(day.apply(plan))
        XCTAssertEqual(day.planned, 6)
        XCTAssertEqual(day.title, "Sunday circuit")
        XCTAssertEqual(day.moves.map(\.name), ["Split squat", "Forearm plank", "Dead bug"])
        XCTAssertEqual(day.moves.map { day.target($0) }, ["8 reps", "30 sec", "9 per side"])
        XCTAssertEqual(day.moves.map { day.goal($0) }, [8, 30, 9])
        XCTAssertEqual(day.minutes(override: 60), 35)
        day.warm = true
        day.append(GymSet(move: "custom.split", reps: 7, pounds: 12.5))
        book.save(day, calendar)
        let saved = try roundTrip(book)
        XCTAssertEqual(saved.day(date(6), calendar).plan, plan)
        XCTAssertEqual(saved.day(date(6), calendar).sets, day.sets)
        var cardio = GymPlan.standard(.upper, week: 2)
        cardio.exercises = []
        cardio.cardioMinutes = 0
        var extra = book.day(date(1), calendar)
        XCTAssertTrue(extra.apply(cardio))
        XCTAssertEqual(extra.minutes(override: 45), 0)
        XCTAssertTrue(extra.pending.isEmpty)
        XCTAssertFalse(extra.finished)
    }

    func testChangesCannotOrphanLoggedOrInProgressSets() {
        var day = GymDay(date: date(), week: 2, focus: .glutes, warm: true)
        let press = GymMove.lower[1]
        let saved = GymSet(move: "press", reps: 8, pounds: 48)
        day.append(saved)
        let draft = GymDraft(reps: 3, load: "52")
        day.editDraft(draft, for: press)
        let original = day.plan
        var change = original
        change.exercises.removeAll { $0.id == press.id }
        XCTAssertFalse(day.apply(change))
        change.exercises.append(LiftTarget(id: press.id, sets: 1))
        XCTAssertFalse(day.apply(change))
        XCTAssertEqual(day.plan, original)
        XCTAssertEqual(day.sets, [saved])
        XCTAssertEqual(day.drafts?[press.id], draft)
        change.exercises = [LiftTarget(id: press.id, sets: 2)]
        XCTAssertTrue(day.apply(change))
        day.append(GymSet(move: press.id, reps: 9, pounds: 52))
        XCTAssertTrue(day.finished)
        change.exercises[0].sets = 1
        XCTAssertFalse(day.apply(change))
        change.exercises[0].sets = 3
        XCTAssertTrue(day.apply(change))
        XCTAssertFalse(day.finished)
        XCTAssertEqual(day.pending.map(\.id), [press.id])
    }

    func testCorrectionsAndRemovalReopenCompletedWork() {
        var day = GymDay(date: date(), week: 1, focus: .upper, warm: true)
        for move in day.moves { day.append(GymSet(move: move.id, reps: 8, pounds: 20)) }
        XCTAssertTrue(day.finished)
        let original = day.sets
        let fixed = GymSet(move: "pull", reps: 12, pounds: 27.5)
        XCTAssertFalse(day.revise(-1, with: fixed))
        XCTAssertFalse(day.revise(0, with: fixed))
        XCTAssertFalse(day.revise(1, with: GymSet(move: "pull", reps: 0, pounds: 20)))
        XCTAssertFalse(day.revise(1, with: GymSet(move: "pull", reps: 10, pounds: .infinity)))
        XCTAssertFalse(day.removeSet(day.sets.count))
        XCTAssertEqual(day.sets, original)
        XCTAssertTrue(day.revise(1, with: fixed))
        XCTAssertEqual(day.sets[1], fixed)
        XCTAssertTrue(day.finished)
        XCTAssertTrue(day.removeSet(1))
        XCTAssertFalse(day.finished)
        XCTAssertEqual(day.pending.map(\.id), ["pull"])
        day.append(fixed)
        XCTAssertTrue(day.finished)
        XCTAssertEqual(day.sets.last, fixed)
    }

    func testRepeatStartsOnOneWeekdayAllowsExceptionsAndCanStop() throws {
        var book = GymBook(anchor: date())
        var regular = GymPlan.standard(.core, week: 2)
        regular.title = "Monday abs"
        XCTAssertTrue(book.setPlan(regular, date: date(7), repeatWeekly: true, stopRepeating: false, calendar: calendar))
        XCTAssertNil(book.recurringPlan(date(), calendar))
        XCTAssertEqual(book.day(date(8), calendar).focus, .upper)
        XCTAssertEqual(book.day(date(14), calendar).plan, regular)
        let once = GymPlan.standard(.rest, week: 3)
        XCTAssertTrue(book.setPlan(once, date: date(14), repeatWeekly: false, stopRepeating: false, calendar: calendar))
        XCTAssertEqual(book.day(date(14), calendar).plan, once)
        XCTAssertEqual(book.day(date(21), calendar).plan, regular)
        XCTAssertFalse(book.setPlan(once, date: date(21), repeatWeekly: true, stopRepeating: true, calendar: calendar))
        XCTAssertEqual(book.day(date(21), calendar).plan, regular)
        XCTAssertTrue(book.setPlan(once, date: date(28), repeatWeekly: false, stopRepeating: true, calendar: calendar))
        let saved = try roundTrip(book)
        XCTAssertEqual(saved.day(date(14), calendar).plan, once)
        XCTAssertEqual(saved.day(date(21), calendar).plan, regular)
        XCTAssertEqual(saved.day(date(28), calendar).plan, once)
        XCTAssertNil(saved.recurringPlan(date(35), calendar))
        XCTAssertEqual(saved.day(date(35), calendar).focus, .glutes)
    }

    func testValidationRejectsInvalidPlansAndRepOrWeightValues() {
        var draft = GymDraft()
        draft.mark(-1)
        XCTAssertEqual(draft.reps, 0)
        draft.mark(100)
        XCTAssertEqual(draft.reps, 99)
        for value in ["0", "-1", "12..5", "nan", "inf", "10000"] {
            draft.load = value
            XCTAssertFalse(draft.validLoad)
            XCTAssertNil(draft.entry(for: GymMove.lower[0]))
        }
        XCTAssertTrue(LiftTarget(id: "press", sets: 20, reps: 99, pounds: 9999.5).valid)
        for bad in [LiftTarget(id: "press", sets: 0), LiftTarget(id: "press", sets: 21),
                    LiftTarget(id: "press", reps: 0), LiftTarget(id: "press", reps: 100),
                    LiftTarget(id: "press", pounds: -5), LiftTarget(id: "unknown"),
                    LiftTarget(id: "custom.blank", name: "   ")] {
            XCTAssertFalse(bad.valid)
        }
        var plan = GymPlan.standard(.upper, week: 1)
        for bad in [-1, 1, 301] {
            plan.cardioMinutes = bad
            XCTAssertFalse(plan.valid)
        }
        plan.cardioMinutes = 300
        XCTAssertTrue(plan.valid)
        plan.exercises.append(LiftTarget(id: "pull"))
        XCTAssertFalse(plan.valid)
    }
    func testLaterRowCanBeEditedAndCheckedBeforeEarlierRows() throws {
        var book = GymBook(anchor: date())
        var day = book.day(date(), calendar)
        let lift = GymMove.lower[0]
        var plan = day.plan
        plan.exercises = [LiftTarget(id: lift.id, sets: 3, reps: 11, pounds: 45)]
        XCTAssertTrue(day.apply(plan))
        day.changeRow(GymDraft(reps: 9, load: "50,5"), move: lift, slot: 2)
        XCTAssertFalse(day.warm)
        XCTAssertEqual(day.protectedCount(lift), 3)
        XCTAssertEqual(day.firstOpen(lift), 0)
        XCTAssertEqual(day.draft(lift, previous: nil).pounds, 45)
        day.toggleRow(lift, slot: 2, previous: nil)
        XCTAssertTrue(day.warm)
        XCTAssertFalse(day.hasDraft(lift, slot: 2))
        XCTAssertEqual(day.entry(lift, slot: 2), GymSet(move: lift.id, reps: 9, pounds: 50.5))
        XCTAssertNil(day.entry(lift, slot: 0))
        XCTAssertEqual(day.firstOpen(lift), 0)
        plan.exercises[0].sets = 2
        XCTAssertFalse(day.apply(plan))

        day.changeRow(GymDraft(reps: 10, load: "55"), move: lift, slot: 2)
        day.changeRow(GymDraft(reps: 0, load: "-1"), move: lift, slot: 2)
        XCTAssertEqual(day.sets.count, 1)
        XCTAssertEqual(day.entry(lift, slot: 2), GymSet(move: lift.id, reps: 10, pounds: 55))
        book.save(day, calendar)
        var restored = try roundTrip(book).day(date(), calendar)
        XCTAssertEqual(restored.entry(lift, slot: 2), day.entry(lift, slot: 2))
        restored.toggleRow(lift, slot: 2, previous: nil)
        XCTAssertNil(restored.entry(lift, slot: 2))
        XCTAssertEqual(restored.rowDraft(lift, slot: 2, previous: nil), GymDraft(reps: 10, load: "55"))
        XCTAssertFalse(restored.apply(plan))
        restored.toggleRow(lift, slot: 2, previous: nil)
        XCTAssertEqual(restored.entry(lift, slot: 2), day.entry(lift, slot: 2))
        restored.toggleRow(lift, slot: 2, previous: nil)
        restored.clearRow(lift, slot: 2)
        XCTAssertFalse(restored.hasDraft(lift, slot: 2))
        XCTAssertEqual(restored.protectedCount(lift), 0)
        XCTAssertTrue(restored.apply(plan))
        restored.toggleRow(lift, slot: 1, previous: nil)
        XCTAssertEqual(restored.entry(lift, slot: 1), GymSet(move: lift.id, reps: 11, pounds: 45))
    }

    func testGuidedModeFillsHolesAndPreservesDraftsWhenAnEarlierSetIsUnchecked() throws {
        var day = GymDay(date: date(), week: 2, focus: .glutes, warm: true)
        let press = GymMove.lower[1]
        let thrust = GymMove.lower[0]
        let first = GymDraft(reps: 8, load: "26")
        let second = GymDraft(reps: 4, load: "30")
        day.editDraft(first, for: press)
        day.changeRow(second, move: press, slot: 1)
        day.toggleRow(thrust, slot: 1, previous: nil)
        day.append(try XCTUnwrap(day.draft(press, previous: nil).entry(for: press)))
        XCTAssertEqual(day.firstOpen(press), 1)
        XCTAssertEqual(day.draft(press, previous: nil), second)
        day.toggleRow(press, slot: 0, previous: nil)
        XCTAssertEqual(day.draft(press, previous: nil), first)
        XCTAssertEqual(day.rowDraft(press, slot: 1, previous: nil), second)
        day.toggleRow(press, slot: 1, previous: nil)
        day.append(try XCTUnwrap(day.draft(press, previous: nil).entry(for: press)))
        XCTAssertNil(day.firstOpen(press))
        XCTAssertEqual(day.entry(press, slot: 0)?.reps, 8)
        XCTAssertEqual(day.entry(press, slot: 1)?.reps, 4)
        XCTAssertEqual(day.sets.map(\.move), [thrust.id, press.id, press.id])
        XCTAssertTrue(day.removeSet(1))
        XCTAssertEqual(day.firstOpen(press), 1)
        XCTAssertEqual(day.entry(press, slot: 0)?.reps, 8)
        XCTAssertNotNil(day.entry(thrust, slot: 1))
    }

    func testUnslottedLegacyLogsAndDraftResumeWithoutRenumberingAfterRemoval() throws {
        let raw = #"{"date":43200,"week":2,"focus":"Glutes","warm":true,"sets":[{"move":"press","reps":8},{"move":"thrust","reps":10},{"move":"press","reps":12}],"drafts":{"thrust":{"reps":3,"load":"45"}}}"#
        var day = try JSONDecoder().decode(GymDay.self, from: Data(raw.utf8))
        let press = GymMove.lower[1]
        let thrust = GymMove.lower[0]
        XCTAssertEqual(day.entry(press, slot: 1)?.reps, 12)
        XCTAssertEqual(day.entry(thrust, slot: 0)?.reps, 10)
        XCTAssertEqual(day.rowDraft(thrust, slot: 1, previous: nil).reps, 3)
        XCTAssertTrue(day.removeSet(0))
        XCTAssertNil(day.entry(press, slot: 0))
        XCTAssertEqual(day.entry(press, slot: 1)?.reps, 12)
        XCTAssertEqual(day.firstOpen(press), 0)
        XCTAssertEqual(day.firstOpen(thrust), 1)
    }

    func testBadRowsDoNotStartSessionOrCorruptLog() {
        var day = GymDay(date: date(), week: 1, focus: .glutes)
        let move = GymMove.lower[0]
        for slot in [-1, 1, 20] {
            day.changeRow(GymDraft(reps: 8), move: move, slot: slot)
            day.toggleRow(move, slot: slot, previous: nil)
            XCTAssertFalse(day.hasDraft(move, slot: slot))
        }
        day.toggleRow(GymMove.upper[0], slot: 0, previous: nil)
        day.changeRow(GymDraft(reps: 8, load: "12..5"), move: move, slot: 0)
        day.toggleRow(move, slot: 0, previous: nil)
        XCTAssertTrue(day.sets.isEmpty)
        XCTAssertFalse(day.warm)
        XCTAssertTrue(day.hasDraft(move, slot: 0))
        day.clearRow(move, slot: 0)
        day.toggleRow(move, slot: 0, previous: nil)
        day.clearRow(move, slot: 0)
        XCTAssertEqual(day.entry(move, slot: 0)?.reps, 8)
    }
}
