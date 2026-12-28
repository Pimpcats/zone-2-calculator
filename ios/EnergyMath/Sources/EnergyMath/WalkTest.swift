import Foundation

struct WalkStage {
    let name: String
    let mph: Double
    let grade: Int
}

/// One answer captures both breathing and the ability to speak in full sentences.
enum WalkSpeech: String, Codable {
    case easy, comfortable, difficult
}

struct WalkResult: Codable {
    let index: Int
    let bpm: Int?
    let speech: WalkSpeech
    let effort: Int

    var comfortable: Bool {
        (1...4).contains(index) && speech == .comfortable && (3...4).contains(effort)
    }
}

/// Pass monotonic seconds from the same clock for both the timer and BLE callbacks.
/// Each step waits for the walker to set the treadmill and confirm before starting.
struct WalkTest {
    static let stages = [
        WalkStage(name: "Warm up", mph: 2.0, grade: 0),
        WalkStage(name: "Flat walk", mph: 2.5, grade: 0),
        WalkStage(name: "First incline", mph: 2.5, grade: 1),
        WalkStage(name: "Second incline", mph: 2.5, grade: 2),
        WalkStage(name: "Last incline", mph: 2.5, grade: 3),
        WalkStage(name: "Cool down", mph: 2.0, grade: 0)
    ]
    static let duration = 300
    private(set) var index = 0
    private(set) var results: [WalkResult] = []
    private(set) var complete = false
    private(set) var elapsed: TimeInterval = 0
    private var started: TimeInterval?
    private var offset: TimeInterval = 0
    private var samples: [Int: Int] = [:]

    var stage: WalkStage { Self.stages[index] }
    var isCoolingDown: Bool { index == Self.stages.count - 1 }
    var running: Bool { started != nil }
    var remaining: Int { Self.duration - Int(elapsed) }
    var averageBPM: Int? {
        // Suppress sparse data. Never fill gaps with zero or a previous reading.
        guard samples.count >= 30 else { return nil }
        return Int((Double(samples.values.reduce(0, +)) / Double(samples.count)).rounded())
    }

    mutating func resume(at now: TimeInterval) {
        guard !running, !complete, remaining > 0 else { return }
        offset = elapsed
        started = now
    }

    mutating func tick(at now: TimeInterval) {
        guard let started else { return }
        elapsed = min(Double(Self.duration), max(elapsed, offset + (now - started)))
        if remaining == 0 { self.started = nil }
    }

    mutating func pause(at now: TimeInterval) {
        tick(at: now)
        started = nil
    }

    mutating func record(bpm: Int, at now: TimeInterval) {
        guard let started, now >= started, bpm > 0 else { return }
        let second = Int(offset + (now - started))
        guard ((Self.duration - 60)..<Self.duration).contains(second) else { return }
        // At most one observed value per active second, even if BLE delivers a burst.
        samples[second] = bpm
    }

    mutating func finishStage(speech: WalkSpeech, effort: Int) {
        guard !complete, remaining == 0, (1...10).contains(effort) else { return }
        results.append(WalkResult(index: index, bpm: averageBPM, speech: speech, effort: effort))
        if isCoolingDown {
            complete = true
        } else if speech == .difficult || effort >= 5 {
            coolDown()
        } else {
            prepare(index + 1)
        }
    }

    mutating func coolDown() {
        guard !isCoolingDown, !complete else { return }
        prepare(Self.stages.count - 1)
    }

    private mutating func prepare(_ next: Int) {
        index = next
        elapsed = 0
        offset = 0
        started = nil
        samples.removeAll()
    }
}

struct WalkDay: Codable {
    let date: Date
    let results: [WalkResult]
    // Use the gentlest qualifying setting as a starting point.
    var firstMatch: WalkResult? { results.first(where: { $0.comfortable }) }
}

struct WalkHistory: Codable {
    private(set) var days: [WalkDay] = []

    mutating func save(_ day: WalkDay, calendar: Calendar = .current) {
        // A warm-up followed directly by a cool-down is not a comparison day.
        guard day.results.contains(where: { (1...4).contains($0.index) }) else { return }
        days.removeAll { calendar.isDate($0.date, inSameDayAs: day.date) }
        days.insert(day, at: 0)
        days = Array(days.prefix(3))
    }

    var sharedSetting: Int? {
        guard days.count == 3 else { return nil }
        return (1...4).first { index in
            days.allSatisfy { day in
                day.results.contains { $0.index == index && $0.comfortable }
            }
        }
    }
}
