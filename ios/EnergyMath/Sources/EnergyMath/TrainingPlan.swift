import Foundation

extension GymMove {
    static let library = lower + upper + core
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
    func draft(_ move: GymMove, previous: GymSet?) -> GymDraft {
        if let draft = drafts?[move.id] { return draft }
        let prior = sets.last { $0.move == move.id }
        let initial = prescription(move)?.pounds ?? (focus == .light ? nil : previous?.pounds)
        let load = prior == nil ? initial : prior?.pounds
        return GymDraft(reps: 0, load: GymDraft.format(load))
    }

    mutating func editDraft(_ value: GymDraft, for move: GymMove) {
        guard warm, pending.contains(where: { $0.id == move.id }) else { return }
        if drafts == nil { drafts = [:] }
        drafts?[move.id] = value
    }

    mutating func apply(_ next: GymPlan) -> Bool {
        guard next.valid else { return false }
        // Moving or renaming a workout must not orphan a single set or partial rep.
        for move in moves {
            let needed = count(move) + (drafts?[move.id] == nil ? 0 : 1)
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
        guard sets.indices.contains(index) else { return false }
        sets.remove(at: index)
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
