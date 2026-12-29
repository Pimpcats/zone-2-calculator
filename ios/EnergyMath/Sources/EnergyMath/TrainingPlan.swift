import Foundation

extension GymMove {
    static let library = lower + upper + core + homeGlutes
    var isCustom: Bool { id.hasPrefix("custom.") }
}

/// Only store changes to the catalog, so existing plans retain their coaching text.
struct LiftTarget: Identifiable, Equatable, Codable {
    let id: String
    var name: String? = nil
    var sets = 1
    var reps: Int? = nil
    var pounds: Double? = nil

    var move: GymMove {
        GymMove.library.first { $0.id == id } ??
            GymMove(id: id, name: name ?? "Custom exercise", reps: 8...12,
                    instruction: "", sensation: "")
    }

    var valid: Bool {
        let customName = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let known = GymMove.library.contains(where: { $0.id == id })
        return (known || (move.isCustom && !customName.isEmpty && customName.count <= 60)) &&
            (1...20).contains(sets) && (1...99).contains(reps ?? 1) &&
            GymDraft.validWeight(pounds)
    }
}

struct GymPlan: Codable, Equatable {
    var focus: GymFocus
    var title: String
    var exercises: [LiftTarget]
    var cardioMinutes: Int?

    static func standard(_ focus: GymFocus, week: Int) -> GymPlan {
        GymPlan(focus: focus, title: focus.rawValue, exercises: focus.moves.map {
            LiftTarget(id: $0.id, sets: $0.sets(week: week, light: focus == .light))
        }, cardioMinutes: nil)
    }

    var valid: Bool {
        title.count <= 60 && Set(exercises.map(\.id)).count == exercises.count &&
            exercises.allSatisfy(\.valid) &&
            (cardioMinutes == nil || cardioMinutes == 0 || (5...300).contains(cardioMinutes ?? 0))
    }
}

/// An unfinished set is distinct from a logged set. Keep text while a weight is being typed.
struct GymDraft: Equatable, Codable {
    var reps: Int = 0
    var load: String = ""

    static func validWeight(_ value: Double?) -> Bool {
        guard let value else { return true }
        return value.isFinite && value > 0 && value < 10_000
    }

    var pounds: Double? {
        guard let mass = Double(load.replacingOccurrences(of: ",", with: ".")),
              Self.validWeight(mass) else { return nil }
        return mass
    }
    var validLoad: Bool { load.isEmpty || pounds != nil }

    static func format(_ weight: Double?) -> String {
        guard let weight else { return "" }
        let value = String(weight)
        return value.hasSuffix(".0") ? String(value.dropLast(2)) : value
    }

    mutating func mark(_ count: Int) { reps = max(0, min(99, count)) }
    func entry(for move: GymMove) -> GymSet? {
        guard (1...99).contains(reps), validLoad else { return nil }
        return GymSet(move: move.id, reps: reps, pounds: pounds)
    }
}

struct WeekPlan: Codable {
    var starting: Date
    var plan: GymPlan?
}

extension GymDay {
    var plan: GymPlan { custom ?? .standard(focus, week: week) }
    var title: String {
        let name = custom?.title.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return name.isEmpty ? focus.rawValue : name
    }
    var moves: [GymMove] { custom?.exercises.map(\.move) ?? focus.moves }
    func prescription(_ move: GymMove) -> LiftTarget? { custom?.exercises.first { $0.id == move.id } }
    func target(_ move: GymMove) -> String {
        guard let count = prescription(move)?.reps else { return move.target }
        return "\(count) \(move.unit)"
    }
    func goal(_ move: GymMove) -> Int { prescription(move)?.reps ?? move.reps.lowerBound }
    // Stable row positions let the user finish set 3 before set 1. The log stays
    // chronological for undo, history and suggesting the last weight used.
    private var slots: [Int] {
        if let loggedSlots, loggedSlots.count == sets.count { return loggedSlots }
        var counts: [String: Int] = [:]
        return sets.map { entry in
            let row = counts[entry.move, default: 0]
            counts[entry.move] = row + 1
            return row
        }
    }

    private func includes(_ move: GymMove, _ slot: Int) -> Bool {
        (0..<total(move)).contains(slot) && moves.contains(where: { $0.id == move.id })
    }

    private func logIndex(_ move: GymMove, slot: Int) -> Int? {
        let positions = slots
        return sets.indices.first { sets[$0].move == move.id && positions[$0] == slot }
    }

    func entry(_ move: GymMove, slot: Int) -> GymSet? {
        guard let index = logIndex(move, slot: slot) else { return nil }
        return sets[index]
    }

    func firstOpen(_ move: GymMove) -> Int? {
        guard moves.contains(where: { $0.id == move.id }) else { return nil }
        let positions = slots
        let taken = Set(sets.indices.compactMap { sets[$0].move == move.id ? positions[$0] : nil })
        return (0..<total(move)).first { !taken.contains($0) }
    }

    // The original key still denotes the first open row. A later row has its
    // own key until it becomes the first open row.
    private func draftKey(_ move: GymMove, _ slot: Int) -> String {
        firstOpen(move) == slot ? move.id : "\(move.id)#\(slot)"
    }

    func hasDraft(_ move: GymMove, slot: Int) -> Bool {
        drafts?[draftKey(move, slot)] != nil
    }

    func protectedCount(_ move: GymMove) -> Int {
        for slot in (0..<total(move)).reversed() {
            if entry(move, slot: slot) != nil || hasDraft(move, slot: slot) { return slot + 1 }
        }
        return 0
    }

    func rowDraft(_ move: GymMove, slot: Int, previous: GymSet?) -> GymDraft {
        guard includes(move, slot) else { return GymDraft() }
        if let saved = entry(move, slot: slot) {
            return GymDraft(reps: saved.reps, load: GymDraft.format(saved.pounds))
        }
        if let draft = drafts?[draftKey(move, slot)] { return draft }
        let prior = sets.last { $0.move == move.id }
        let initial = prescription(move)?.pounds ?? (focus == .light ? nil : previous?.pounds)
        return GymDraft(reps: 0, load: GymDraft.format(prior == nil ? initial : prior?.pounds))
    }

    func draft(_ move: GymMove, previous: GymSet?) -> GymDraft {
        guard let slot = firstOpen(move) else { return GymDraft() }
        return rowDraft(move, slot: slot, previous: previous)
    }

    mutating func editDraft(_ value: GymDraft, for move: GymMove) {
        guard warm, let slot = firstOpen(move) else { return }
        changeRow(value, move: move, slot: slot)
    }

    mutating func changeRow(_ value: GymDraft, move: GymMove, slot: Int) {
        guard includes(move, slot) else { return }
        if let index = logIndex(move, slot: slot) {
            if let replacement = value.entry(for: move) { revise(index, with: replacement) }
            return
        }
        let key = draftKey(move, slot)
        if drafts == nil { drafts = [:] }
        drafts?[key] = value
    }

    mutating func clearRow(_ move: GymMove, slot: Int) {
        guard includes(move, slot), entry(move, slot: slot) == nil else { return }
        let key = draftKey(move, slot)
        drafts?[key] = nil
    }

    mutating func logRow(_ entry: GymSet, move: GymMove, slot: Int) {
        guard includes(move, slot), entry.move == move.id, logIndex(move, slot: slot) == nil,
              (1...99).contains(entry.reps), GymDraft.validWeight(entry.pounds) else { return }
        let wasFirst = firstOpen(move) == slot
        clearRow(move, slot: slot)
        loggedSlots = slots + [slot]
        sets.append(entry)
        if wasFirst, let next = firstOpen(move) {
            let promoted = drafts?.removeValue(forKey: "\(move.id)#\(next)")
            drafts?[move.id] = promoted
        }
    }

    mutating func toggleRow(_ move: GymMove, slot: Int, previous: GymSet?) {
        guard includes(move, slot) else { return }
        var draft = rowDraft(move, slot: slot, previous: previous)
        if let index = logIndex(move, slot: slot) {
            removeSet(index)
            changeRow(draft, move: move, slot: slot)
        } else {
            if draft.reps == 0 { draft.mark(goal(move)) }
            guard let entry = draft.entry(for: move) else { return }
            warm = true
            logRow(entry, move: move, slot: slot)
        }
    }

    mutating func apply(_ next: GymPlan) -> Bool {
        guard next.valid else { return false }
        // Moving or renaming a workout must not orphan a single set or partial rep.
        for move in moves {
            let needed = protectedCount(move)
            if needed > 0 && (next.exercises.first { $0.id == move.id }?.sets ?? 0) < needed {
                return false
            }
        }
        focus = next.focus
        custom = next
        return true
    }

    @discardableResult mutating func revise(_ index: Int, with entry: GymSet) -> Bool {
        guard sets.indices.contains(index), sets[index].move == entry.move,
              (1...99).contains(entry.reps), GymDraft.validWeight(entry.pounds) else { return false }
        sets[index] = entry
        return true
    }

    @discardableResult mutating func removeSet(_ index: Int) -> Bool {
        guard sets.indices.contains(index),
              let move = moves.first(where: { $0.id == sets[index].move }) else { return false }
        let oldFirst = firstOpen(move)
        var positions = slots
        positions.remove(at: index)
        sets.remove(at: index)
        loggedSlots = positions
        if let oldFirst, firstOpen(move) != oldFirst {
            let displaced = drafts?.removeValue(forKey: move.id)
            drafts?["\(move.id)#\(oldFirst)"] = displaced
        }
        return true
    }
}

extension GymBook {
    func recurringPlan(_ date: Date, _ cal: Calendar = .current) -> GymPlan? {
        let weekday = Self.weekday(date, cal)
        return weekly?.last(where: {
            Self.weekday($0.starting, cal) == weekday && cal.startOfDay(for: $0.starting) <= cal.startOfDay(for: date)
        })?.plan
    }
    func repeats(on date: Date) -> Bool { recurringPlan(date) != nil }

    @discardableResult mutating func setPlan(_ plan: GymPlan, date: Date, repeatWeekly: Bool,
                                             stopRepeating: Bool, calendar: Calendar = .current) -> Bool {
        guard !repeatWeekly || !stopRepeating else { return false }
        var session = day(date, calendar)
        guard session.apply(plan) else { return false }
        if repeatWeekly || stopRepeating {
            let weekday = Self.weekday(date, calendar)
            let start = calendar.startOfDay(for: date)
            var timeline = weekly ?? []
            timeline.removeAll { Self.weekday($0.starting, calendar) == weekday && $0.starting >= start }
            timeline.append(WeekPlan(starting: start, plan: repeatWeekly ? plan : nil))
            weekly = timeline
        }
        save(session, calendar)
        return true
    }
}
