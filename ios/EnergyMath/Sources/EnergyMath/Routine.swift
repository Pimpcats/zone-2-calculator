import Foundation

struct GymMove: Identifiable {
    let id: String
    let name: String
    let reps: ClosedRange<Int>
    let instruction: String
    let sensation: String
    var videoSets: [HomeGluteSet] = []
    var intervalCue: String? = nil

    var unit: String { id == "plank" || isHomeGlute ? "sec" : (id == "bug" ? "per side" : "reps") }
    var usesLoad: Bool { id != "plank" && id != "bug" && !isHomeGlute }
    var target: String {
        let range = reps.lowerBound == reps.upperBound ? "\(reps.lowerBound)" : "\(reps.lowerBound)–\(reps.upperBound)"
        return "\(range) \(unit)"
    }
    func sets(week: Int, light: Bool) -> Int {
        if isHomeGlute { return videoSets.count }
        return week == 1 || light || id == "abduction" ? 1 : 2
    }

    static let lower = [
        GymMove(id: "thrust", name: "Hip thrust machine", reps: 8...12,
                instruction: "Place the pad across your hips. Plant both feet and lift until your shoulders, hips and knees line up. Pause, then lower slowly.",
                sensation: "Both glutes squeeze at the top. Keep your ribs down so your lower back stays comfortable."),
        GymMove(id: "press", name: "Leg press", reps: 8...12,
                instruction: "Keep your hips against the pad. Bend your knees in line with your toes, then push through your whole foot. Keep your knees soft at the top.",
                sensation: "Glutes and thighs push together. Shorten the range if your heels or hips lift."),
        GymMove(id: "abduction", name: "Seated hip abduction", reps: 12...15,
                instruction: "Sit tall with the pads outside your knees. Open your legs slowly, pause and control the return.",
                sensation: "Feel the outer sides of both glutes working. Keep your torso still."),
        GymMove(id: "curl", name: "Seated leg curl", reps: 10...12,
                instruction: "Line your knees up with the pivot. Place the roller above your heels. Curl down and back, then slowly straighten your legs.",
                sensation: "The backs of your thighs do the work. Keep your hips on the seat.")
    ]
    static let upper = [
        GymMove(id: "chest", name: "Chest press", reps: 8...12,
                instruction: "Adjust the seat so the handles line up with your chest. Press forward with straight wrists, then ease back.",
                sensation: "Chest and the backs of your arms. Keep your shoulders down against the pad."),
        GymMove(id: "pull", name: "Lat pulldown", reps: 8...12,
                instruction: "Secure your thighs under the pad. Pull the bar toward your upper chest, elbows down toward your ribs. Return with control.",
                sensation: "The sides of your back below your armpits. Keep your neck relaxed."),
        GymMove(id: "shoulders", name: "Shoulder press", reps: 8...12,
                instruction: "Start with the handles at shoulder height. Keep your back against the pad and press up. Lower slowly.",
                sensation: "Shoulders and upper arms. Keep your ribs down and avoid arching."),
        GymMove(id: "row", name: "Seated cable row", reps: 8...12,
                instruction: "Sit tall. Draw the handle toward your lower ribs. Pause briefly, then reach forward without rocking.",
                sensation: "The muscles between your shoulder blades tighten. Relax your neck.")
    ]
    static let core = [
        GymMove(id: "crunch", name: "Ab crunch machine", reps: 10...15,
                instruction: "Set the pads comfortably. Exhale as you curl your ribs toward your hips. Pause, then return slowly.",
                sensation: "Your abs shorten and tighten. Keep your hands light and your neck relaxed."),
        GymMove(id: "bug", name: "Dead bug", reps: 6...6,
                instruction: "Lie on your back with knees above hips and arms up. Lower one arm and the opposite leg, return, then switch sides.",
                sensation: "Your abs hold your back steady against the floor. Shorten your reach if your back lifts."),
        GymMove(id: "plank", name: "Forearm plank", reps: 10...20,
                instruction: "Put elbows below shoulders. Lift onto forearms and toes or knees. Hold a straight line from shoulders to hips and breathe.",
                sensation: "Your abs and glutes brace together. End the hold when your hips start to sag.")
    ]
}

enum GymFocus: String, Codable, CaseIterable {
    case glutes = "Glutes", upper = "Upper body", light = "Light glutes", core = "Abs", rest = "Rest day"

    var moves: [GymMove] {
        switch self {
        case .glutes, .light: return GymMove.lower
        case .upper: return GymMove.upper
        case .core: return GymMove.core
        case .rest: return []
        }
    }
    var hasCardio: Bool { self != .light && self != .rest }
    static let schedule: [GymFocus] = [.glutes, .upper, .glutes, .core, .glutes, .core, .rest]
}

struct GymSet: Codable, Equatable {
    var move: String
    var reps: Int
    var pounds: Double?
}

struct GymDay: Codable {
    let date: Date
    let week: Int
    var focus: GymFocus
    var warm = false
    var sets: [GymSet] = []
    // Optional for compatibility with the original v1 JSON store.
    var custom: GymPlan? = nil
    var drafts: [String: GymDraft]? = nil
    // One per completed set in chronological order. Old logs used consecutive rows.
    var loggedSlots: [Int]? = nil

    func total(_ move: GymMove) -> Int { prescription(move)?.sets ?? move.sets(week: week, light: focus == .light) }
    func count(_ move: GymMove) -> Int { sets.filter { $0.move == move.id }.count }
    var planned: Int { moves.reduce(0) { $0 + total($1) } }
    var pending: [GymMove] { moves.filter { count($0) < total($0) } }
    var finished: Bool { planned > 0 && pending.isEmpty }
    func minutes(override: Int) -> Int {
        if let minutes = custom?.cardioMinutes { return minutes }
        guard focus.hasCardio else { return 0 }
        return override > 0 ? min(60, max(5, override)) : 10 + 5 * week
    }
    mutating func append(_ entry: GymSet) {
        guard warm, let move = moves.first(where: { $0.id == entry.move }),
              let slot = firstOpen(move) else { return }
        logRow(entry, move: move, slot: slot)
    }
}

/// Calendar arithmetic avoids 24-hour stepping across daylight-saving transitions.
/// The plan starts in the current Monday–Sunday week. Completed sessions pin their own week.
struct GymBook: Codable {
    var anchor: Date
    private(set) var days: [GymDay] = []
    var weekly: [WeekPlan]? = nil

    static func weekday(_ date: Date, _ cal: Calendar = .current) -> Int {
        (cal.component(.weekday, from: date) + 5) % 7
    }
    static func monday(_ date: Date, _ cal: Calendar = .current) -> Date {
        cal.date(byAdding: .day, value: -weekday(date, cal), to: cal.startOfDay(for: date)) ?? date
    }
    func elapsedWeeks(_ date: Date, _ cal: Calendar = .current) -> Int {
        let span = cal.dateComponents([.day], from: Self.monday(anchor, cal), to: Self.monday(date, cal)).day ?? 0
        return max(0, span / 7)
    }
    func week(_ date: Date, _ cal: Calendar = .current) -> Int {
        min(4, elapsedWeeks(date, cal) + 1)
    }
    func menuWeek(_ date: Date, _ cal: Calendar = .current) -> Int {
        elapsedWeeks(date, cal) % 4 + 1
    }
    func day(_ date: Date, _ cal: Calendar = .current) -> GymDay {
        if let saved = days.first(where: { cal.isDate($0.date, inSameDayAs: date) }) { return saved }
        let weekday = Self.weekday(date, cal)
        // Wednesday is the video workout every week. Stored sessions and explicit
        // repeats take precedence, including legacy light days and partial sets.
        let template = recurringPlan(date, cal) ?? (weekday == 2 ? .homeGlutes(cardioMinutes: 0) : nil)
        return GymDay(date: date, week: week(date, cal),
                      focus: template?.focus ?? GymFocus.schedule[weekday], custom: template)
    }
    mutating func save(_ day: GymDay, _ cal: Calendar = .current) {
        days.removeAll { cal.isDate($0.date, inSameDayAs: day.date) }
        days.insert(day, at: 0)
    }
    func latest(_ move: GymMove, before date: Date, _ cal: Calendar = .current) -> GymSet? {
        let midnight = cal.startOfDay(for: date)
        return days.filter { $0.date < midnight }.sorted { $0.date > $1.date }
            .lazy.compactMap { day in day.sets.last(where: { $0.move == move.id }) }.first
    }
}
