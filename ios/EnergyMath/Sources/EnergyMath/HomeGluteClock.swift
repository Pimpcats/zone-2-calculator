import Foundation

/// Build a session from the rows still open on this date. A draft stores
/// cumulative seconds within its own set, not the overall video position.
struct HomeGluteClock {
    private(set) var steps: [HomeGluteInterval] = []
    private(set) var position = 0
    private(set) var elapsed = 0
    private(set) var remaining = 0
    private(set) var duration = 0

    init(day: GymDay) {
        guard day.plan.isOriginalHomeGlutes else { return }
        for step in HomeGluteInterval.sequence {
            guard day.entry(step.move, slot: step.slot) == nil else { continue }
            if step.isRest {
                if step.seconds == 10, day.entry(step.move, slot: step.slot + 1) != nil {
                    // The left side was logged out of order. Rest before the next move.
                    steps.append(HomeGluteInterval(move: step.move, slot: step.slot, cue: "Rest",
                        seconds: 20, isRest: true, completesSet: false, startSeconds: step.startSeconds,
                        videoStart: step.videoStart))
                } else {
                    steps.append(step)
                }
                continue
            }
            let progress = day.rowDraft(step.move, slot: step.slot, previous: nil).reps
            // A manually filled but unchecked target still needs explicit work.
            let offset = progress >= day.goal(step.move) ? 0 : max(0, progress - step.startSeconds)
            if offset >= step.seconds { continue }
            steps.append(HomeGluteInterval(move: step.move, slot: step.slot, cue: step.cue,
                seconds: step.seconds - offset, isRest: false, completesSet: step.completesSet,
                startSeconds: step.startSeconds + offset, videoStart: step.videoStart + offset))
        }
        if steps.last?.isRest == true { steps.removeLast() }
        duration = steps.reduce(0) { $0 + $1.seconds }
        remaining = duration
    }

    var current: HomeGluteInterval? { steps.indices.contains(position) ? steps[position] : nil }
    var next: HomeGluteInterval? { steps.indices.contains(position + 1) ? steps[position + 1] : nil }
    var secondsLeft: Int { (current?.seconds ?? 0) - elapsed }

    /// Persist work at transitions and on pause. Never give credit for rest.
    func savePartial(in day: inout GymDay) {
        guard let step = current, !step.isRest, elapsed > 0,
              day.entry(step.move, slot: step.slot) == nil else { return }
        let seconds = step.startSeconds + elapsed
        day.changeRow(GymDraft(reps: seconds), move: step.move, slot: step.slot)
    }

    mutating func advance(seconds: Int, day: inout GymDay) {
        var pending = seconds
        while pending > 0, let step = current {
            let amount = min(secondsLeft, pending)
            elapsed += amount
            remaining -= amount
            pending -= amount
            guard elapsed == step.seconds else { return }
            if step.completesSet && day.entry(step.move, slot: step.slot) == nil {
                day.warm = true
                let entry = GymSet(move: step.move.id, reps: step.startSeconds + elapsed, pounds: nil)
                day.logRow(entry, move: step.move, slot: step.slot)
            } else {
                savePartial(in: &day)
            }
            position += 1
            elapsed = 0
        }
    }
}
