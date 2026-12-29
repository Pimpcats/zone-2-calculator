import Foundation

/// Bluetooth SIG Heart Rate Measurement (0x2A37). A malformed packet must not
/// turn into a valid sample by treating half of a UInt16 as a UInt8.
struct HeartPacket {
    let bpm: Int
    let rr: [Double]  // milliseconds

    static func decode(_ bytes: [UInt8]) -> HeartPacket? {
        guard bytes.count >= 2 else { return nil }
        let flags = bytes[0]
        guard flags & 0x06 != 0x04 else { return nil } // supported, but no contact
        var cursor = 1
        func read16() -> Int? {
            guard cursor + 1 < bytes.count else { return nil }
            defer { cursor += 2 }
            return Int(bytes[cursor]) | (Int(bytes[cursor + 1]) << 8)
        }
        var bpm: Int
        if flags & 0x01 != 0 {
            guard let value = read16() else { return nil }
            bpm = value
        } else {
            bpm = Int(bytes[cursor])
            cursor += 1
        }
        if flags & 0x08 != 0 {
            guard read16() != nil else { return nil } // skip energy expended
        }

        var intervals: [Double] = []
        if flags & 0x10 != 0 {
            guard cursor < bytes.count else { return nil }
            while cursor < bytes.count {
                guard let raw = read16() else { return nil }
                intervals.append(Double(raw) * 1000 / 1024)
            }
        }
        guard cursor == bytes.count else { return nil }
        // Some straps report zero while still transmitting usable beat timing.
        if bpm == 0 {
            guard !intervals.isEmpty, intervals.allSatisfy({ (300.0...2000.0).contains($0) }) else { return nil }
            bpm = Int((60000 * Double(intervals.count) / intervals.reduce(0, +)).rounded())
        }
        guard HRAccumulator.validBpm.contains(bpm) else { return nil }
        return HeartPacket(bpm: bpm, rr: intervals)
    }
}

/// Let normal readings through unchanged. An abrupt step needs a second,
/// similar reading before it can affect the UI, alerts or statistics.
struct HeartFilter {
    private var last: (bpm: Int, time: Double)?
    private var candidate: (bpm: Int, time: Double)?

    mutating func accept(_ bpm: Int, at time: Double) -> Bool {
        guard time.isFinite, HRAccumulator.validBpm.contains(bpm) else { return false }
        if let last {
            guard time >= last.time else { return false }
            let limit = min(25, max(15, last.bpm / 6))
            if time - last.time <= HRAccumulator.measuredMaxGap && abs(bpm - last.bpm) > limit {
                if let prior = candidate, abs(prior.bpm - bpm) <= 8 {
                    guard time - prior.time >= 0.35 else { return false }
                } else {
                    candidate = (bpm, time)
                    return false
                }
            }
        }
        candidate = nil
        last = (bpm, time)
        return true
    }
}

private func trimmedBPM(_ sorted: [Int], removing n: Int) -> Int {
    let middle = sorted.dropFirst(n).dropLast(n)
    return Int((Double(middle.reduce(0, +)) / Double(middle.count)).rounded())
}

/// Highest sustained reading in this capture. A five-second window needs
/// observed samples at both ends. Ignore the most extreme pair of values.
struct SustainedPeak {
    private var origin: Double?
    private var lastTime: Double?
    private var samples: [(second: Double, bpm: Int)] = []
    private(set) var best = 0

    mutating func interrupt() {
        samples.removeAll(keepingCapacity: true)
        origin = nil
        lastTime = nil
    }

    @discardableResult
    mutating func add(_ bpm: Int, at time: Double) -> Int {
        guard time.isFinite, HRAccumulator.validBpm.contains(bpm) else { return best }
        if let lastTime {
            guard time >= lastTime else { return best }
            if time - lastTime > 2.25 { interrupt() }
        }
        if origin == nil { origin = time }
        lastTime = time
        // Align to the first packet so a little scheduling jitter is harmless.
        let second = (time - (origin ?? time)).rounded()
        guard samples.last?.second != second else { return best }
        samples.removeAll { $0.second < second - 5 }
        samples.append((second, bpm))
        guard samples.count >= 5, samples.first?.second == second - 5 else { return best }
        best = max(best, trimmedBPM(samples.map { $0.bpm }.sorted(), removing: 1))
        return best
    }
}

/// Five-minute resting test. The first minute is for settling. Each observed
/// second gets at most one vote, regardless of Bluetooth notification bursts.
/// Coverage and stability cutoffs are signal-quality heuristics.
struct RestingWindow {
    private var samples: [Int: Int] = [:]
    private var offset: Double?
    private var lastElapsed: Double?
    private var afterSettling = 0
    private(set) var best: Int?
    var coveredSeconds: Int { samples.count }

    /// Read at completion of the test. A clean minute alone cannot rescue a
    /// test missing over a quarter of the overall or post-settling readings.
    var result: Int? {
        guard coveredSeconds >= 225, afterSettling >= 180 else { return nil }
        return best
    }

    mutating func add(_ bpm: Int, elapsed: Double) {
        guard (0.0..<300.0).contains(elapsed), elapsed >= (lastElapsed ?? 0),
              HRAccumulator.validBpm.contains(bpm), bpm >= 30 else { return }
        if offset == nil { offset = elapsed - floor(elapsed) }
        lastElapsed = elapsed
        let aligned = Int((elapsed - (offset ?? 0)).rounded())
        let second = elapsed < 60 ? min(aligned, 59) : min(299, max(60, aligned))
        guard samples[second] == nil else { return }
        samples[second] = bpm
        if second >= 60 { afterSettling += 1 }
        guard second >= 119 else { return }
        let values = ((second - 59)...second).compactMap { samples[$0] }.sorted()
        guard values.count >= 48 else { return }
        let trim = values.count / 10
        guard values[values.count - 1 - trim] - values[trim] <= 10 else { return }
        let mean = trimmedBPM(values, removing: trim)
        best = min(best ?? mean, mean)
    }
}
