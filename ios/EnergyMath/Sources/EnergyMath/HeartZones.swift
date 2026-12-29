import Foundation

/// Integer cut points shared by alerts, history, graphs and the live timer.
/// Both displayed endpoints of Zone 2 belong to Zone 2. Higher zones start
/// at the next beat. Integer arithmetic avoids 180 * 0.7 truncating to 125.
struct HeartZones: Equatable {
    let maxHR: Int
    private let starts: [Int]

    init(maxHR: Int, resting: Int? = nil, manual: ClosedRange<Int>? = nil, adaptive: Int? = nil) {
        let m = min(250, max(50, maxHR))
        self.maxHR = m
        let r = resting.flatMap { (25...(m - 15)).contains($0) ? $0 : nil } ?? 0
        func point(_ percent: Int) -> Int { r + (m - r) * percent / 100 }
        var low = point(60), high = point(70)
        if let manual, manual.lowerBound >= 25, manual.upperBound <= 250 {
            low = manual.lowerBound
            high = manual.upperBound
        } else if let adaptive, (50...250).contains(adaptive) {
            high = adaptive
            low = max(25, high - (point(70) - point(60)))
        }
        // Retain the ordinary outer cutoffs where possible. If a personalized
        // band overlaps one, fit the remaining bands into the space available.
        let first = min(point(50), low - 1)
        let fourth = point(80) > high + 1 ? point(80) : high + max(2, (m - high) / 3)
        let fifth = point(90) > fourth ? point(90) : fourth + max(1, (m - fourth) / 2)
        starts = [0, first, low, high + 1, fourth, fifth]
    }

    func lower(_ zone: Int) -> Int { starts[min(5, max(0, zone))] }
    func upper(_ zone: Int) -> Int {
        zone >= 5 ? max(maxHR, lower(5)) : lower(zone + 1) - 1
    }
    func classify(_ bpm: Int) -> Int {
        (1...5).reversed().first { bpm >= starts[$0] } ?? 0
    }
    func label(_ zone: Int) -> String {
        zone == 5 ? "\(lower(zone))+" : "\(lower(zone))–\(upper(zone))"
    }
    /// Preserve the actual band used when each sample arrived.
    func graphPosition(_ bpm: Int) -> Double {
        let zone = classify(bpm)
        guard zone > 0 else { return 0 }
        let within = (Double(bpm - lower(zone)) + 0.5) / Double(upper(zone) - lower(zone) + 1)
        return Double(zone - 1) + min(1, within)
    }
}

/// Credit only observed intervals. A gap, pause or change of scale ends the
/// streak. Split transitions at the midpoint instead of awarding a whole
/// interval to the destination zone.
struct ZoneLedger {
    private(set) var totals = Array(repeating: 0.0, count: 6)
    private(set) var run = LiveZoneRun()
    private(set) var changedScale = false
    private var previousScale: HeartZones?

    mutating func interrupt() { run.interrupt() }

    mutating func observe(_ bpm: Int, at t: Double, scale: HeartZones, credit: HRAccumulator.Credit?) {
        if let previousScale, scale != previousScale {
            interrupt()
            changedScale = true
        }
        previousScale = scale
        let z = scale.classify(bpm)
        if let last = run.zone, !run.isStale(at: t), let credit, !credit.interpolated,
           credit.seconds > 0, credit.seconds <= HRAccumulator.measuredMaxGap {
            totals[last] += credit.seconds / 2
            totals[z] += credit.seconds / 2
        }
        run.observe(zone: z, at: t, credit: credit)
    }
}

/// Newest first. A repeat on the same day replaces that day's earlier test.
struct RestingBaseline {
    let days: Int
    let average: Int?
    init(_ readings: [(Date, Int)], calendar: Calendar = .current) {
        var seen = Set<Date>()
        var samples = [Int]()
        for (date, bpm) in readings where (25...250).contains(bpm) {
            if seen.insert(calendar.startOfDay(for: date)).inserted { samples.append(bpm) }
            if samples.count == 3 { break }
        }
        days = samples.count
        average = days == 3 ? (samples.reduce(0, +) + 1) / 3 : nil
    }
}

/// A time-based, not beat-count-based, window for the experimental HRV estimate.
/// A break in beat timing must not look like a sustained threshold crossing.
struct RRWindow {
    private var entries: [(ms: Double, usable: Bool)] = []
    private var duration = 0.0
    private var lastPacket: Double?
    private var lastCheck: Double?
    private var badStreak = 0
    var clean: [Double] { entries.compactMap { $0.usable ? $0.ms : nil } }
    var ready: Bool {
        duration >= 120_000 && entries.filter { !$0.usable }.count * 20 <= entries.count
    }
    mutating func append(_ beats: [Double], at now: Double) -> Bool {
        var reset = false
        if let lastPacket, now - lastPacket > 3 || now < lastPacket {
            self = RRWindow()
            reset = true
        }
        for raw in beats {
            let recent = clean.suffix(7).sorted()
            let valid = (300.0...2000.0).contains(raw)
            let middle = recent.isEmpty ? raw : recent[recent.count / 2]
            let usable = valid && abs(raw - middle) <= middle * 0.12
            badStreak = usable ? 0 : badStreak + 1
            if !valid || badStreak >= 3 {
                self = RRWindow()
                reset = true
                continue
            }
            entries.append((raw, usable))
            duration += raw
            while let first = entries.first, duration - first.ms >= 120_000 {
                duration -= first.ms
                entries.removeFirst()
            }
        }
        lastPacket = now
        return reset
    }
    mutating func due(at now: Double) -> Bool {
        guard ready, now - (lastCheck ?? -100) >= 5 else { return false }
        lastCheck = now
        return true
    }
}

enum HeartSummary {
    static func average(_ sessions: [(Int, Double)]) -> Int {
        var weighted = 0.0
        var seconds = 0.0
        for (bpm, duration) in sessions where HRAccumulator.validBpm.contains(bpm) && duration.isFinite && duration > 0 {
            weighted += Double(bpm) * duration
            seconds += duration
        }
        guard seconds > 0, weighted.isFinite else { return 0 }
        return Int((weighted / seconds).rounded())
    }
}
