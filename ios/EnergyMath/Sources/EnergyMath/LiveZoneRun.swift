import Foundation

/// One continuous spell at the current intensity. This does not rewrite the
/// workout's accumulated zone totals, which can include short interpolated gaps.
struct LiveZoneRun {
    private(set) var zone: Int?
    private(set) var seconds: TimeInterval = 0
    private var lastTime: TimeInterval?

    var zoneTwoSeconds: TimeInterval { zone == 2 ? seconds : 0 }

    func isStale(at time: TimeInterval) -> Bool {
        guard let lastTime else { return false }
        return !time.isFinite || time < lastTime || time - lastTime > HRAccumulator.measuredMaxGap
    }

    mutating func observe(zone next: Int, at time: TimeInterval, credit: HRAccumulator.Credit?) {
        guard time.isFinite, (0...5).contains(next) else { interrupt(); return }
        defer { zone = next; lastTime = time }
        // Count only intervals with a measured reading in this zone at both ends.
        guard next > 0, zone == next, !isStale(at: time), let credit,
              !credit.interpolated, credit.seconds > 0, credit.seconds <= HRAccumulator.measuredMaxGap
        else { seconds = 0; return }
        seconds += credit.seconds
    }

    mutating func interrupt() { self = LiveZoneRun() }
}
