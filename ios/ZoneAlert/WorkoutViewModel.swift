import Foundation
import SwiftUI
import UIKit
import UserNotifications

/// What kind of workout — drives where distance/pace come from.
enum ExerciseType: String, CaseIterable, Identifiable {
    case treadmill   = "Treadmill"
    case outdoorRun  = "Outdoor run"
    case outdoorWalk = "Outdoor walk"
    case indoorBike  = "Indoor bike"
    case outdoorBike = "Outdoor bike"
    case elliptical  = "Elliptical"
    case rowing      = "Rowing"
    case other       = "Other"

    var id: String { rawValue }

    enum DistanceSource { case gps, speed, none }
    /// Where distance *can* come from. GPS types still need the GPS toggle on.
    var distanceSource: DistanceSource {
        switch self {
        case .treadmill, .indoorBike: return .speed
        case .outdoorRun, .outdoorWalk, .outdoorBike: return .gps
        case .elliptical, .rowing, .other: return .none
        }
    }
    var isIndoor: Bool {
        switch self {
        case .treadmill, .indoorBike, .elliptical, .rowing: return true
        case .outdoorRun, .outdoorWalk, .outdoorBike, .other: return false
        }
    }
    var icon: String {
        switch self {
        case .treadmill, .outdoorRun: return "figure.run"
        case .outdoorWalk: return "figure.walk"
        case .indoorBike, .outdoorBike: return "bicycle"
        case .elliptical: return "figure.elliptical"
        case .rowing: return "figure.rower"
        case .other: return "figure.mixed.cardio"
        }
    }
}

/// Owns the live session: heart rate (BLE strap) + distance/pace (GPS) + duration,
/// calories, time-in-zone, the HR history for the graph, peak HR, and the alert band.
final class WorkoutViewModel: ObservableObject {

    // Live metrics
    @Published var bpm: Int? = nil
    @Published var currentZone: Int = 0
    @Published private(set) var ledger = ZoneLedger()
    var liveRun: LiveZoneRun { ledger.run }
    private var sessionPeak = SustainedPeak()
    private var testPeak = SustainedPeak()
    @Published private(set) var observedPeak = 0
    private var observingPeak = false
    private var restingWindow = RestingWindow()
    private var restingStart = 0.0
    @Published private(set) var restingRetry = false
    @Published private(set) var restingCoverage = 0
    var baseline: RestingBaseline {
        RestingBaseline(store?.measurements.filter { $0.stableWindow == true && $0.kind == "resting" }
            .map { ($0.date, $0.bpm) } ?? [])
    }
    @Published var peakBpm: Int = 0
    @Published var lowBpm: Int = 0     // lowest reading seen (for resting-HR measurement)
    @Published var duration: TimeInterval = 0
    @Published var calories: Double = 0
    var timeInZone: [Double] { ledger.totals }
    @Published var hrHistory: [Double] = []
    @Published var active = false
    @Published var notifStatus: String = "Checking…"

    // Workout goal countdown (target total time)
    var workoutGoalSec = 0                 // 0 = no goal
    @Published var goalReached = false
    var goalRemaining: Int { max(0, workoutGoalSec - Int(duration)) }

    // 5-minute resting-HR test
    @Published var restingTesting = false
    @Published var restingRemaining = 0      // seconds left
    @Published var restingLow = 0            // lowest HR seen during the test
    @Published var restingResult = 0         // final resting HR after the test
    private var restingTimer: Timer?
    private let restingTestLength = 300

    // 60-second heart-rate recovery test
    @Published var recoveryTesting = false
    @Published var recoveryRemaining = 0
    @Published var recoveryStartHR = 0
    @Published var recoveryResult = 0      // bpm dropped in 60s
    private var recoveryTimer: Timer?

    // Interval timer (VO2): hard for a set time, then recover until HR returns to Zone 2.
    @Published var intervalActive = false
    @Published var intervalIsWork = true       // true = hard phase, false = recovering
    @Published var intervalRemaining = 0        // hard-phase countdown
    @Published var intervalRound = 0
    @Published var intervalRecoverElapsed = 0   // seconds spent recovering this round
    @Published var intervalLastRecoverSec = 0   // recovery time of the last completed round
    @Published var intervalRecoveredInTime = false
    @Published var intervalHasResult = false
    private var intervalWorkSec = 30
    private var intervalRounds = 5
    private var intervalTimer: Timer?

    // Settings (pushed in from the persisted @AppStorage values)
    private(set) var age: Int = 40
    private(set) var isMale: Bool = true
    private(set) var weightKg: Double = 75
    private(set) var restingHR: Int = 60
    private(set) var bandZone: Int = 2         // the zone you want to stay inside
    private(set) var mhrOverride: Int? = nil   // measured Max HR (from VO2 test), if locked in
    private(set) var manualFloor: Int? = nil   // direct bpm floor (manual band mode)
    private(set) var manualCeiling: Int? = nil // direct bpm ceiling (manual band mode)
    private(set) var useHRR: Bool = false      // Heart-Rate Reserve (adaptive) zone math
    var exerciseType: ExerciseType = .treadmill {
        didSet { if exerciseType.distanceSource == .speed { lastIndoorDuration = duration } }
    }
    var treadmillMph: Double = 3.0
    var treadmillGradePct: Double = 0            // incline, percent grade (3.5 = 3.5 %)
    var treadmillJogging = false                 // jogging rather than walking at 3–5 mph
    var heightCm: Double = 173                   // for the resting-expenditure estimate
    var gpsEnabled = false                       // outdoor distance via GPS; off by default
    private var indoorDistMiles = 0.0
    private var lastIndoorDuration = 0.0

    /// Distance source after applying the GPS toggle (outdoor needs GPS on).
    private var effectiveDistanceSource: ExerciseType.DistanceSource {
        switch exerciseType.distanceSource {
        case .speed: return .speed
        case .gps:   return gpsEnabled ? .gps : .none
        case .none:  return .none
        }
    }

    // OwnZone-style HRV warm-up test
    @Published var ownzoneTesting = false
    @Published var ownzoneRemaining = 0
    @Published var ownzoneRMSSD: Double = 0      // current HRV (ms)
    @Published var ownzoneBaseline: Double = 0   // highest HRV seen (easy effort)
    @Published var ownzoneThresholdHR = 0        // detected aerobic threshold HR (0 = none)
    @Published var ownzoneNotReached = false     // test finished without crossing 0.75
    private var ownzoneTimer: Timer?
    private let ownzoneLength = 300
    private var lastOwnzoneStage = -1
    @Published var ownzoneAlpha1: Double = 0          // DFA-α1 (≈0.75 = aerobic threshold)
    // Raw diagnostic log of the threshold test (for validation / recalibration)
    private(set) var ownzoneSamples: [(t: Int, stage: Int, label: String, bpm: Int, rmssd: Double, alpha1: Double)] = []
    private(set) var ownzoneRRLog: [Double] = []
    var ownzoneHasData: Bool { !ownzoneSamples.isEmpty }

    // Adaptive HRV zones: during a workout, watch DFA-α1 and, once per day, set today's
    // Zone-2 ceiling to the HR where α1 drops through 0.75 (the aerobic threshold).
    var adaptiveHRVEnabled = false
    @Published var adaptiveThresholdHR = 0      // today's detected aerobic-threshold HR (0 = not yet)
    @Published var adaptiveAlpha1: Double = 0   // live α1 for display while detecting

    /// Guided ramp stages for the threshold test (escalating effort, ~1 min each).
    /// A gradual climb to push HR up through the aerobic threshold — never an all-out sprint.
    static let ownzoneStages: [(label: String, seconds: Int)] = [
        ("Easy walk", 60),
        ("Brisk walk", 60),
        ("Light jog", 60),
        ("Steady jog", 60),
        ("Harder run", 60),
    ]
    var ownzoneElapsed: Int { ownzoneLength - ownzoneRemaining }
    var ownzoneStageIndex: Int {
        var acc = 0
        for (i, s) in Self.ownzoneStages.enumerated() {
            acc += s.seconds
            if ownzoneElapsed < acc { return i }
        }
        return Self.ownzoneStages.count - 1
    }
    var ownzoneStageLabel: String { Self.ownzoneStages[ownzoneStageIndex].label }
    var ownzoneStageSeconds: Int { Self.ownzoneStages[ownzoneStageIndex].seconds }
    var ownzoneStageRemaining: Int {
        var acc = 0
        for s in Self.ownzoneStages {
            acc += s.seconds
            if ownzoneElapsed < acc { return acc - ownzoneElapsed }
        }
        return 0
    }
    var ownzoneNextStageLabel: String? {
        let next = ownzoneStageIndex + 1
        return next < Self.ownzoneStages.count ? Self.ownzoneStages[next].label : nil
    }

    let hrm = HeartRateManager()
    let loc = LocationTracker()
    let health = HealthStore()
    let liveActivity = LiveActivityManager()
    var liveBannerEnabled = true   // show the Live Activity during workouts (Settings toggle)

    private func liveStatus(_ v: Int) -> String {
        if v < floorBpm { return "low" }
        if v > ceilingBpm { return "high" }
        return "in"
    }

    /// Show the Live Activity during a workout, or any time the banner option is on
    /// and a strap is connected; otherwise end it.
    func syncLiveActivity() {
        if active && liveBannerEnabled {   // Island/banner only during an active workout
            let b = hrm.connected && liveRun.zone != nil ? (bpm ?? 0) : 0
            liveActivity.start(bpm: b, zone: b > 0 ? currentZone : 0, floor: floorBpm, ceiling: ceilingBpm, status: b > 0 ? liveStatus(b) : "missing")
        } else {
            liveActivity.end()
        }
    }

    /// History store, injected from the app, used for auto-save on disconnect.
    var store: WorkoutStore?

    private var timer: Timer?
    private var startDate: TimeInterval?
    private var accumulated: TimeInterval = 0
    private var hr = HRAccumulator()             // time-weighted heart-rate totals
    private var treadmill = TreadmillAccumulator()
    private var sessionRecordID = UUID()         // one id per session, so re-saving replaces
    private var sessionSaved = false
    private var disconnectWork: DispatchWorkItem?

    /// Time-weighted average, so bursts or sparse stretches of readings don't skew it.
    var avgBpm: Int { Int(hr.averageBpm.rounded()) }

    // MARK: - Energy estimates (all approximate)

    /// Gross treadmill estimate from speed, grade, weight and time (ACSM equations).
    @Published var treadmillCalories: Double = 0

    var restingKcalPerMin: Double {
        Energy.restingKcalPerMin(weightKg: weightKg, heightCm: heightCm, age: age, isMale: isMale)
    }
    /// Heart-rate estimate minus what you'd have burned at rest over the same tracked time.
    var activeCalories: Double {
        Energy.activeKcal(gross: calories, restPerMin: restingKcalPerMin, seconds: hr.trackedSeconds)
    }
    var treadmillActiveCalories: Double {
        Energy.activeKcal(gross: treadmillCalories, restPerMin: restingKcalPerMin, seconds: treadmill.seconds)
    }
    var hasTreadmillEstimate: Bool { treadmill.seconds > 0 }
    /// Shares of the workout with real readings, with short gaps filled in, and with no
    /// heart-rate data at all (dropouts, strap connected late).
    var hrCoverage: (measured: Double, interpolated: Double, missing: Double) {
        hr.coverage(duration: duration)
    }
    var hrInterpolatedSeconds: Double { hr.interpolatedSeconds }
    var hrMissingSeconds: Double { max(0, duration - hr.trackedSeconds) }

    /// Snapshot of the current session for saving to history.
    func makeRecord() -> WorkoutRecord {
        WorkoutRecord(id: sessionRecordID, date: Date(), duration: duration, distanceMiles: distanceMiles,
                      calories: calories, avgBpm: avgBpm, peakBpm: peakBpm, timeInZone: timeInZone,
                      exerciseType: exerciseType.rawValue,
                      activeCalories: activeCalories,
                      treadmillCalories: hasTreadmillEstimate ? treadmillCalories : nil,
                      treadmillActiveCalories: hasTreadmillEstimate ? treadmillActiveCalories : nil,
                      hrTrackedSeconds: hr.trackedSeconds,
                      hrInterpolatedSeconds: hr.interpolatedSeconds)
    }

    init() {
        hrm.onReading = { [weak self] bpm in self?.ingest(bpm: bpm) }
        hrm.onNoReading = { [weak self] in self?.lostSignal() }
        hrm.onRR = { [weak self] rrs in self?.handleRR(rrs) }
        hrm.onDisconnect = { [weak self] in
            self?.lostSignal()
            self?.scheduleAutoSave()
            self?.syncLiveActivity()
        }
        hrm.onReconnect = { [weak self] in self?.cancelAutoSave(); self?.syncLiveActivity() }
        loadTodayThreshold()
        liveActivity.endOrphaned()   // clear any Island/banner left over from a prior session
    }

    // MARK: - Auto-save (never lose a workout)

    /// Strap dropped: if a real workout is running, save it after a short grace
    /// period (in case it auto-reconnects). Cancelled if it reconnects in time.
    private func scheduleAutoSave() {
        guard active else { return }
        disconnectWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.autoSaveIfNeeded() }
        disconnectWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 25, execute: work)
    }

    private func cancelAutoSave() {
        disconnectWork?.cancel()
        disconnectWork = nil
    }

    /// Save the current session to history once (if it's substantial), then pause.
    @discardableResult
    func autoSaveIfNeeded() -> Bool {
        guard !sessionSaved, duration >= 60, let store = store else { return false }
        let rec = makeRecord()
        store.add(rec)
        sessionSaved = true
        if active { pause() }
        notifyAutoSaved(rec.duration)
        return true
    }

    private func notifyAutoSaved(_ dur: TimeInterval) {
        let c = UNMutableNotificationContent()
        c.title = "Workout auto-saved"
        c.body = "Strap disconnected — your \(WorkoutViewModel.clock(dur)) workout was saved to Progress."
        c.sound = .default
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil))
    }

    /// Apply persisted settings and recompute the alert band.
    func apply(age: Int, isMale: Bool, weightKg: Double, restingHR: Int,
               bandZone: Int, mhrOverride: Int?, manualFloor: Int?, manualCeiling: Int?,
               useHRR: Bool, adaptiveHRV: Bool = false) {
        let prior = zones
        self.age = min(120, max(1, age))
        self.isMale = isMale
        self.weightKg = weightKg
        self.restingHR = max(30, restingHR)
        self.bandZone = bandZone
        self.mhrOverride = mhrOverride.flatMap { (50...250).contains($0) ? $0 : nil }
        self.manualFloor = manualFloor
        self.manualCeiling = manualCeiling
        self.useHRR = useHRR
        if adaptiveHRVEnabled != adaptiveHRV || self.zones != prior { resetRR() }
        self.adaptiveHRVEnabled = adaptiveHRV
        if adaptiveHRV { loadTodayThreshold() }
        refreshZones(from: prior)
        objectWillChange.send()
    }

    // Derived values
    var mhr: Int { mhrOverride ?? Zones.mhr(age: age) }
    var usingMeasuredMax: Bool { mhrOverride != nil }
    var manualRange: ClosedRange<Int>? {
        guard let low = manualFloor, let high = manualCeiling,
              low >= 25, low < high, high <= 250 else { return nil }
        return low...high
    }
    var usingManualBand: Bool { manualRange != nil }
    var usingAdaptiveBand: Bool { !usingManualBand && adaptiveHRVEnabled && (50...250).contains(adaptiveThresholdHR) }
    var targetZone: Int { usingManualBand || usingAdaptiveBand ? 2 : min(5, max(1, bandZone)) }
    var validReserve: Bool { useHRR && restingHR <= mhr - 15 }
    var zones: HeartZones {
        HeartZones(maxHR: mhr, resting: validReserve ? restingHR : nil,
                   manual: manualRange, adaptive: usingAdaptiveBand ? adaptiveThresholdHR : nil)
    }
    var zoneMethod: String {
        if usingManualBand { return "Custom Zone 2" }
        if usingAdaptiveBand { return "Estimated HRV Zone 2" }
        return validReserve ? "Heart rate reserve" : "% of max HR"
    }
    var floorBpm: Int { zones.lower(targetZone) }
    var ceilingBpm: Int { targetZone == 5 ? 250 : zones.upper(targetZone) }
    private func refreshZones(from prior: HeartZones) {
        hrm.floorBpm = floorBpm
        hrm.ceilingBpm = ceilingBpm
        if prior != zones {
            ledger.interrupt()
            currentZone = bpm.map { zones.classify($0) } ?? 0
        }
        if active { syncLiveActivity() }
    }

    var distanceMiles: Double {
        switch effectiveDistanceSource {
        case .speed: return indoorDistMiles
        case .gps:   return loc.distanceMeters / 1609.344
        case .none:  return 0
        }
    }
    var paceSecPerMile: Double? {
        switch effectiveDistanceSource {
        case .speed: return treadmillMph > 0 ? 3600.0 / treadmillMph : nil
        case .gps:
            guard distanceMiles > 0.02, duration > 0 else { return nil }
            return duration / distanceMiles
        case .none:  return nil
        }
    }
    var connected: Bool { hrm.connected }
    var bluetoothReady: Bool { hrm.bluetoothReady }
    var statusText: String { hrm.statusText }

    /// Cooper/Uth heart-rate-ratio VO2max estimate: 15.3 × (HRmax / HRrest).
    func vo2maxEstimate(usingMax hrMax: Int) -> Double {
        guard restingHR > 0, hrMax > 0 else { return 0 }
        return 15.3 * Double(hrMax) / Double(restingHR)
    }

    // MARK: - Session control

    func connect() { hrm.startScanning() }
    func disconnectStrap() {
        cancelAutoSave()
        autoSaveIfNeeded()      // user took the strap off — save what they did
        ledger.interrupt()
        hrm.disconnect()
        syncLiveActivity()
    }

    func start() {
        if adaptiveHRVEnabled {
            let prior = zones
            loadTodayThreshold()
            refreshZones(from: prior)
        }
        sessionPeak.interrupt()
        resetRR()
        active = true
        hrm.alertsEnabled = true     // zone alerts only while actively working out
        if duration == 0 { goalReached = false }   // fresh start resets the goal alert
        sessionSaved = false
        startDate = ProcessInfo.processInfo.systemUptime - accumulated
        ledger.interrupt()
        hr.begin(at: ProcessInfo.processInfo.systemUptime)
        lastIndoorDuration = duration
        if effectiveDistanceSource == .gps { loc.start() }   // only when outdoor + GPS toggle on
        startTimer()
        syncLiveActivity()
    }

    func pause() {
        active = false
        hrm.alertsEnabled = false    // stop zone alerts when paused/ended
        accumulated = duration
        loc.pause()
        timer?.invalidate()
        ledger.interrupt()
        hr.pause()
        syncLiveActivity()
    }

    func reset() {
        active = false
        hrm.alertsEnabled = false    // stop zone alerts once the workout is ended/reset
        goalReached = false
        accumulated = 0
        duration = 0
        calories = 0
        indoorDistMiles = 0
        lastIndoorDuration = 0
        ledger.interrupt()
        ledger = ZoneLedger()
        sessionPeak = SustainedPeak()
        hrHistory = []
        peakBpm = 0
        hr = HRAccumulator()
        treadmill = TreadmillAccumulator()
        treadmillCalories = 0
        sessionRecordID = UUID()
        sessionSaved = false
        cancelAutoSave()
        startDate = nil
        loc.reset()
        timer?.invalidate()
        syncLiveActivity()
    }

    func beginPeakTest() {
        testPeak = SustainedPeak()
        observedPeak = 0
        observingPeak = true
    }
    func endPeakTest() { observingPeak = false }
    func resetLow() { lowBpm = 0 }

    // MARK: - 5-minute resting-HR test

    func startRestingTest() {
        guard !hrm.demoMode, connected else { return }
        restingWindow = RestingWindow()
        restingStart = ProcessInfo.processInfo.systemUptime
        restingRetry = false
        restingCoverage = 0
        restingTesting = true
        restingRemaining = restingTestLength
        restingLow = 0
        restingResult = 0
        restingTimer?.invalidate()
        let t = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in self?.restingTick() }
        RunLoop.main.add(t, forMode: .common)
        restingTimer = t
    }

    func cancelRestingTest() {
        restingTesting = false
        restingTimer?.invalidate()
        restingTimer = nil
    }

    private func restingTick() {
        guard restingTesting else { return }
        restingRemaining = max(0, restingTestLength - Int(ProcessInfo.processInfo.systemUptime - restingStart))
        if restingRemaining <= 0 {
            restingResult = restingWindow.result ?? 0
            restingRetry = restingResult == 0
            if restingResult > 0 { store?.addMeasurement(kind: "resting", bpm: restingResult, stableWindow: true) }
            cancelRestingTest()
        }
    }

    // MARK: - Interval timer (VO2: hard interval → recover to Zone 2)

    var intervalTotalRounds: Int { intervalRounds }
    /// Top of Zone 2 — the HR you must drop back to during recovery.
    var zone2Ceiling: Int { zones.upper(2) }

    func startIntervals(work: Int, rounds: Int) {
        intervalWorkSec = max(5, work); intervalRounds = max(1, rounds)
        intervalActive = true
        intervalIsWork = true
        intervalRound = 1
        intervalRemaining = intervalWorkSec
        intervalRecoverElapsed = 0
        intervalLastRecoverSec = 0
        intervalRecoveredInTime = false
        intervalHasResult = false
        announceInterval(work: true)
        intervalTimer?.invalidate()
        let t = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in self?.intervalTick() }
        RunLoop.main.add(t, forMode: .common)
        intervalTimer = t
    }

    func stopIntervals() {
        intervalActive = false
        intervalTimer?.invalidate()
        intervalTimer = nil
    }

    private func intervalTick() {
        guard intervalActive else { return }
        if intervalIsWork {
            intervalRemaining -= 1
            if intervalRemaining <= 0 {          // hard phase done → start recovery
                intervalIsWork = false
                intervalRecoverElapsed = 0
                announceInterval(work: false)
            }
            return
        }
        // Recovery phase: count up until HR drops back to Zone 2.
        intervalRecoverElapsed += 1
        let hr = bpm ?? 0
        let recovered = hr > 0 && hr <= zone2Ceiling
        let tooLong = intervalRecoverElapsed >= intervalWorkSec * 4    // safety cap
        guard recovered || tooLong else { return }

        intervalLastRecoverSec = intervalRecoverElapsed
        intervalRecoveredInTime = recovered && intervalRecoverElapsed <= intervalWorkSec
        intervalHasResult = true
        announceRecovery(recovered: recovered)

        if intervalRound >= intervalRounds || tooLong {
            stopIntervals()
            if intervalRound >= intervalRounds { hrm.say("Workout complete. Great job.") }
        } else {
            intervalRound += 1
            intervalIsWork = true
            intervalRemaining = intervalWorkSec
            announceInterval(work: true)
        }
    }

    private func announceInterval(work: Bool) {
        hrm.say(work ? "Go hard" : "Ease off. Recover to zone two.")
        UINotificationFeedbackGenerator().notificationOccurred(work ? .warning : .success)
    }

    private func announceRecovery(recovered: Bool) {
        if recovered {
            hrm.say("Recovered in \(intervalLastRecoverSec) seconds. " +
                    (intervalRecoveredInTime ? "On target. You can add thirty seconds next time."
                                             : "Took longer than the interval. Stay here."))
        } else {
            hrm.say("Didn't reach zone two. Stay at this interval.")
        }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    // MARK: - Heart-rate recovery test (60s drop after hard effort)

    func startRecoveryTest() {
        guard let b = bpm, b > 0 else { return }
        recoveryTesting = true
        recoveryRemaining = 60
        recoveryStartHR = b
        recoveryResult = 0
        recoveryTimer?.invalidate()
        let t = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in self?.recoveryTick() }
        RunLoop.main.add(t, forMode: .common)
        recoveryTimer = t
    }

    func cancelRecoveryTest() {
        recoveryTesting = false
        recoveryTimer?.invalidate()
        recoveryTimer = nil
    }

    private func recoveryTick() {
        guard recoveryTesting else { return }
        recoveryRemaining -= 1
        if recoveryRemaining <= 0 {
            if let b = bpm { recoveryResult = max(0, recoveryStartHR - b) }
            if recoveryResult > 0 { store?.addMeasurement(kind: "recovery", bpm: recoveryResult) }
            cancelRecoveryTest()
        }
    }

    // MARK: - OwnZone-style HRV warm-up (aerobic-threshold detection)

    func startOwnzoneTest() {
        resetRR()
        ownzoneTesting = true
        ownzoneRemaining = ownzoneLength
        ownzoneRMSSD = 0
        ownzoneBaseline = 0
        ownzoneThresholdHR = 0
        ownzoneNotReached = false
        ownzoneAlpha1 = 0
        ownzoneSamples = []
        ownzoneRRLog = []
        lastOwnzoneStage = -1
        ownzoneTimer?.invalidate()
        let t = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in self?.ownzoneTick() }
        RunLoop.main.add(t, forMode: .common)
        ownzoneTimer = t
    }

    func cancelOwnzoneTest() {
        ownzoneTesting = false
        ownzoneTimer?.invalidate()
        ownzoneTimer = nil
    }

    // MARK: - Adaptive HRV zones (live daily threshold)

    private var rrWindow = RRWindow()
    private var baselineAlpha = 0.0
    private var belowCount = 0

    private func resetRR() {
        rrWindow = RRWindow()
        baselineAlpha = 0
        belowCount = 0
        adaptiveAlpha1 = 0
        ownzoneAlpha1 = 0
        ownzoneRMSSD = 0
    }

    private func handleRR(_ rrs: [Double]) {
        guard !hrm.demoMode, let b = bpm,
              ownzoneTesting || (adaptiveHRVEnabled && active && !usingManualBand && adaptiveThresholdHR == 0)
        else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if rrWindow.append(rrs, at: now) {
            baselineAlpha = 0
            belowCount = 0
            adaptiveAlpha1 = 0
            ownzoneAlpha1 = 0
            ownzoneRMSSD = 0
        }
        if ownzoneTesting {
            ownzoneRRLog.append(contentsOf: rrs)
            let recent = Array(rrWindow.clean.suffix(30))
            if recent.count >= 8 {
                var sum = 0.0
                for i in 1..<recent.count {
                    let diff = recent[i] - recent[i-1]
                    sum += diff * diff
                }
                ownzoneRMSSD = (sum / Double(recent.count - 1)).squareRoot()
            }
        }
        guard rrWindow.ready else {
            belowCount = 0
            baselineAlpha = 0
            ownzoneAlpha1 = 0
            adaptiveAlpha1 = 0
            return
        }
        guard rrWindow.due(at: now) else { return }
        guard let alpha = Self.dfaAlpha1(rrWindow.clean), alpha.isFinite else {
            belowCount = 0
            return
        }
        if ownzoneTesting { ownzoneAlpha1 = alpha } else { adaptiveAlpha1 = alpha }
        baselineAlpha = max(baselineAlpha, alpha)
        guard baselineAlpha > 0.85, alpha < 0.75, b > restingHR, b <= mhr else {
            belowCount = 0
            return
        }
        belowCount += 1
        guard belowCount >= 3 else { return }
        if ownzoneTesting {
            if ownzoneThresholdHR == 0 {
                ownzoneThresholdHR = b
                hrm.say("Estimated threshold at \(b).")
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            }
        } else {
            let prior = zones
            saveTodayThreshold(b)
            store?.addMeasurement(kind: "ownzone", bpm: b)
            refreshZones(from: prior)
        }
    }

    private func loadTodayThreshold() {
        let d = UserDefaults.standard.object(forKey: "adaptiveThrDate.v2") as? Date
        if let d, Calendar.current.isDateInToday(d) {
            adaptiveThresholdHR = UserDefaults.standard.integer(forKey: "adaptiveThrBpm.v2")
        } else {
            adaptiveThresholdHR = 0
        }

    }

    private func saveTodayThreshold(_ bpm: Int) {
        adaptiveThresholdHR = bpm
        UserDefaults.standard.set(bpm, forKey: "adaptiveThrBpm.v2")
        UserDefaults.standard.set(Date(), forKey: "adaptiveThrDate.v2")
    }

    private func ownzoneTick() {
        guard ownzoneTesting else { return }
        ownzoneRemaining -= 1
        // Announce each new ramp stage with a voice cue + haptic.
        let stage = ownzoneStageIndex
        if stage != lastOwnzoneStage {
            lastOwnzoneStage = stage
            hrm.say(Self.ownzoneStages[stage].label)
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
        }
        // Per-second diagnostic sample
        ownzoneSamples.append((t: ownzoneElapsed, stage: stage,
                               label: Self.ownzoneStages[stage].label,
                               bpm: bpm ?? 0, rmssd: ownzoneRMSSD, alpha1: ownzoneAlpha1))
        if ownzoneRemaining <= 0 {
            if ownzoneThresholdHR > 0 {
                store?.addMeasurement(kind: "ownzone", bpm: ownzoneThresholdHR)
            } else {
                // α1 never broke through 0.75 — the effort didn't reach threshold.
                ownzoneNotReached = true
                hrm.say("No reliable threshold estimate. Keep a comfortable pace.")
                UINotificationFeedbackGenerator().notificationOccurred(.error)
            }
            cancelOwnzoneTest()
        }
    }

    /// Detrended Fluctuation Analysis short-term scaling exponent (α1), box sizes 4–16 beats.
    static func dfaAlpha1(_ rr: [Double]) -> Double? {
        let count = rr.count
        guard count >= 16 else { return nil }
        let mean = rr.reduce(0, +) / Double(count)
        var y = [Double](repeating: 0, count: count)
        var acc = 0.0
        for i in 0..<count { acc += rr[i] - mean; y[i] = acc }

        var logN = [Double](), logF = [Double]()
        for s in 4...16 where s <= count {
            let boxes = count / s
            guard boxes >= 1 else { continue }
            var sumSq = 0.0, total = 0
            for b in 0..<boxes {
                let start = b * s
                var sx = 0.0, sy = 0.0, sxx = 0.0, sxy = 0.0
                for j in 0..<s {
                    let x = Double(j), v = y[start + j]
                    sx += x; sy += v; sxx += x * x; sxy += x * v
                }
                let denom = Double(s) * sxx - sx * sx
                let slope = denom != 0 ? (Double(s) * sxy - sx * sy) / denom : 0
                let intercept = (sy - slope * sx) / Double(s)
                for j in 0..<s {
                    let resid = y[start + j] - (slope * Double(j) + intercept)
                    sumSq += resid * resid; total += 1
                }
            }
            guard total > 0 else { continue }
            let f = (sumSq / Double(total)).squareRoot()
            if f > 0 { logN.append(log(Double(s))); logF.append(log(f)) }
        }
        guard logN.count >= 2 else { return nil }
        let m = Double(logN.count)
        let sx = logN.reduce(0, +), sy = logF.reduce(0, +)
        var sxx = 0.0, sxy = 0.0
        for i in 0..<logN.count { sxx += logN[i] * logN[i]; sxy += logN[i] * logF[i] }
        let denom = m * sxx - sx * sx
        guard denom != 0 else { return nil }
        return (m * sxy - sx * sy) / denom
    }

    /// Write the diagnostic CSVs (per-second curve + raw R-R) and return their URLs.
    func ownzoneExportURLs() -> [URL] {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        var urls: [URL] = []
        var s = "seconds,stage,label,bpm,rmssd_ms,dfa_alpha1\n"
        for x in ownzoneSamples {
            s += "\(x.t),\(x.stage + 1),\(x.label),\(x.bpm),\(String(format: "%.1f", x.rmssd)),\(String(format: "%.3f", x.alpha1))\n"
        }
        let u1 = dir.appendingPathComponent("zonealert_threshold_curve.csv")
        if (try? s.write(to: u1, atomically: true, encoding: .utf8)) != nil { urls.append(u1) }

        var r = "index,rr_ms\n"
        for (i, rr) in ownzoneRRLog.enumerated() { r += "\(i),\(String(format: "%.1f", rr))\n" }
        let u2 = dir.appendingPathComponent("zonealert_threshold_rr.csv")
        if (try? r.write(to: u2, atomically: true, encoding: .utf8)) != nil { urls.append(u2) }
        return urls
    }

    // MARK: - Notifications / test alert

    /// Refresh the human-readable notification permission status shown in Settings.
    func refreshNotifStatus() {
        UNUserNotificationCenter.current().getNotificationSettings { s in
            DispatchQueue.main.async {
                switch s.authorizationStatus {
                case .authorized:   self.notifStatus = "On"
                case .provisional:  self.notifStatus = "On (quiet)"
                case .ephemeral:    self.notifStatus = "On"
                case .denied:       self.notifStatus = "Off — enable in iOS Settings"
                case .notDetermined: self.notifStatus = "Not yet allowed"
                @unknown default:   self.notifStatus = "Unknown"
                }
            }
        }
    }

    /// Run the test alert: immediate haptic + a notification. Calls `onDenied`
    /// (on the main thread) if the user must enable notifications in iOS Settings.
    func runTestAlert(onDenied: @escaping () -> Void) {
        UINotificationFeedbackGenerator().notificationOccurred(.warning)   // tactile confirmation
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { s in
            switch s.authorizationStatus {
            case .authorized, .provisional, .ephemeral:
                self.hrm.sendTestAlert()
            case .notDetermined:
                center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
                    self.refreshNotifStatus()
                    if granted { self.hrm.sendTestAlert() }
                    else { DispatchQueue.main.async { onDenied() } }
                }
            case .denied:
                DispatchQueue.main.async { onDenied() }
            @unknown default:
                self.hrm.sendTestAlert()
            }
        }
    }

    func openSystemSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
        }
    }

    // MARK: - Data ingestion

    private func lostSignal() {
        bpm = nil
        currentZone = 0
        ledger.interrupt()
        testPeak.interrupt()
        sessionPeak.interrupt()
        resetRR()
        if active { syncLiveActivity() }
    }

    private func ingest(bpm value: Int) {
        guard HRAccumulator.validBpm.contains(value), connected else { lostSignal(); return }
        let timestamp = ProcessInfo.processInfo.systemUptime
        bpm = value
        if value >= 30 && (lowBpm == 0 || value < lowBpm) { lowBpm = value }
        if observingPeak && !hrm.demoMode { observedPeak = testPeak.add(value, at: timestamp) }
        if restingTesting && !hrm.demoMode {
            restingWindow.add(value, elapsed: timestamp - restingStart)
            restingLow = restingWindow.best ?? 0
            restingCoverage = restingWindow.coveredSeconds
        }
        let scale = zones
        currentZone = scale.classify(value)
        guard active else { return }
        peakBpm = sessionPeak.add(value, at: timestamp)
        let contribution = hr.add(bpm: value, at: timestamp)
        let broken = liveRun.zone == nil || liveRun.isStale(at: timestamp)
        ledger.observe(value, at: timestamp, scale: scale, credit: contribution)
        if liveBannerEnabled { syncLiveActivity() }
        if let credit = contribution {
            calories += Energy.keytelKcalPerMin(bpm: credit.bpm, weightKg: weightKg,
                                                age: age, isMale: isMale) * credit.seconds / 60.0
        }
        if broken && !hrHistory.isEmpty { hrHistory.append(-1) }
        hrHistory.append(scale.graphPosition(value))
        if hrHistory.count > 14400 { hrHistory.removeFirst(hrHistory.count - 14400) }
    }

    private func startTimer() {
        timer?.invalidate()
        let t = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func tick() {
        guard active, let s = startDate else { return }
        if liveRun.zone != nil && (!hrm.connected || liveRun.isStale(at: ProcessInfo.processInfo.systemUptime)) {
            lostSignal()
        }
        duration = ProcessInfo.processInfo.systemUptime - s
        if effectiveDistanceSource == .speed {
            let d = duration - lastIndoorDuration
            if d > 0 {
                indoorDistMiles += treadmillMph * d / 3600.0   // integrate speed × time
                if exerciseType == .treadmill {
                    treadmill.add(seconds: d, mph: treadmillMph, gradePct: treadmillGradePct,
                                  jogging: treadmillJogging, weightKg: weightKg)
                    treadmillCalories = treadmill.grossKcal
                }
            }
            lastIndoorDuration = duration
        }
        if workoutGoalSec > 0, !goalReached, Int(duration) >= workoutGoalSec {
            goalReached = true
            hrm.say("Goal reached. \(workoutGoalSec / 60) minutes done.")
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            notifyGoalReached()
        }
    }

    private func notifyGoalReached() {
        let c = UNMutableNotificationContent()
        c.title = "🎯 Workout goal reached"
        c.body = "You hit your \(workoutGoalSec / 60)-minute target. Keep going or finish up."
        c.sound = .default
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil))
    }

    // MARK: - Formatting helpers

    static func clock(_ t: TimeInterval) -> String {
        let s = Int(t)
        return String(format: "%02d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60)
    }
    static func pace(_ secPerMile: Double?) -> String {
        guard let p = secPerMile, p.isFinite, p > 0 else { return "--:--" }
        let s = Int(p.rounded())
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}
