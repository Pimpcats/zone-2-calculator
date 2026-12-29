import SwiftUI
import UserNotifications
import UIKit
import StoreKit
import AVFoundation

// MARK: - App version info (auto-set by CI to 1.0.<build#>)

enum AppInfo {
    static var version: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.0"
    }
    static var build: String {
        (Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? "0"
    }
}

// MARK: - Root (tabs + settings source of truth)

struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var vm = WorkoutViewModel()
    @StateObject private var store = WorkoutStore()
    @StateObject private var studio = Studio()

    @AppStorage("age") private var age: Int = 40
    @AppStorage("isMale") private var isMale: Bool = true
    @AppStorage("weightLbs") private var weightLbs: Double = 165
    @AppStorage("restingHR") private var restingHR: Int = 60
    @AppStorage("bandZone") private var bandZone: Int = 2
    @AppStorage("customBand") private var customBand: Bool = false
    @AppStorage("floorBpmManual") private var floorBpmManual: Int = 114
    @AppStorage("ceilingBpmManual") private var ceilingBpmManual: Int = 133
    @AppStorage("useHRR") private var useHRR: Bool = false
    @AppStorage("voiceEnabled") private var voiceEnabled: Bool = false
    @AppStorage("voiceId") private var voiceId: String = ""
    @AppStorage("liveBanner") private var liveBanner: Bool = true
    @AppStorage("zoneAlerts") private var zoneAlerts: Bool = true
    @AppStorage("useMeasuredMax") private var useMeasuredMax: Bool = false
    @AppStorage("measuredMax") private var measuredMax: Int = 190
    @AppStorage("adaptiveHRV") private var adaptiveHRV: Bool = false
    @AppStorage("exerciseType") private var exerciseType: String = ExerciseType.treadmill.rawValue
    @AppStorage("gpsEnabled") private var gpsEnabled: Bool = false
    @AppStorage("treadmillMph") private var treadmillMph: Double = 3.0
    @AppStorage("treadmillGrade") private var treadmillGrade: Double = 0
    @AppStorage("treadmillJogging") private var treadmillJogging: Bool = false
    @AppStorage("heightIn") private var heightIn: Int = 68
    @AppStorage("workoutGoalMin") private var workoutGoalMin: Int = 30

    private var tests: some View {
        VStack(spacing: 0) {
            Picker("Assessment", selection: $studio.advancedTests) {
                Text("Walk Test").tag(false)
                Text("Advanced").tag(true)
            }
            .pickerStyle(.segmented).padding(.horizontal, 18).padding(.vertical, 10)
            .disabled(vm.restingTesting || vm.ownzoneTesting || vm.intervalActive || vm.recoveryTesting)
            if studio.advancedTests {
                VO2MaxView(vm: vm, restingHR: $restingHR,
                           useMeasuredMax: $useMeasuredMax, measuredMax: $measuredMax,
                           customBand: $customBand, floorBpmManual: $floorBpmManual,
                           ceilingBpmManual: $ceilingBpmManual)
            } else {
                WalkTestView(vm: vm, hrm: vm.hrm)
            }
        }.background(ZA.ink.ignoresSafeArea())
    }

    private var dashboard: some View {
        TabView(selection: $studio.tab) {
            TodayView(vm: vm, store: store)
                .tabItem { Label("Today", systemImage: "calendar") }.tag(AppSection.today)
            WorkoutView(vm: vm, store: store)
                .tabItem { Label("Cardio", systemImage: "waveform.path.ecg") }.tag(AppSection.cardio)
            tests.tabItem { Label("Tests", systemImage: "figure.walk") }.tag(AppSection.tests)
            ProgressTabView(store: store)
                .tabItem { Label("Progress", systemImage: "chart.bar.fill") }.tag(AppSection.progress)
            SettingsView(vm: vm, hrm: vm.hrm, store: store, age: $age, isMale: $isMale, weightLbs: $weightLbs,
                         restingHR: $restingHR, bandZone: $bandZone, customBand: $customBand,
                         floorBpmManual: $floorBpmManual, ceilingBpmManual: $ceilingBpmManual,
                         useHRR: $useHRR, voiceEnabled: $voiceEnabled, voiceId: $voiceId, liveBanner: $liveBanner,
                         zoneAlerts: $zoneAlerts,
                         useMeasuredMax: $useMeasuredMax, measuredMax: $measuredMax)
                .tabItem { Label("Settings", systemImage: "gearshape.fill") }.tag(AppSection.settings)
        }
        .environmentObject(studio)
        .tint(ZA.lime)
        .preferredColorScheme(.dark)
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in studio.refreshDay() }
        .onChange(of: studio.tab) { tab in
            if tab == .cardio {
                requestNotifications()
                if gpsEnabled { vm.loc.requestAuthorization() }
            }
        }
        .onAppear { vm.store = store; applySettings(); vm.hrm.autoConnectIfPinned() }
        .onChange(of: scenePhase) { phase in
            if phase == .active { studio.refreshDay(); vm.hrm.autoConnectIfPinned() }
        }
    }

    var body: some View {
        dashboard
        .onChange(of: age) { _ in applySettings() }
        .onChange(of: isMale) { _ in applySettings() }
        .onChange(of: weightLbs) { _ in applySettings() }
        .onChange(of: restingHR) { _ in applySettings() }
        .onChange(of: bandZone) { _ in applySettings() }
        .onChange(of: customBand) { on in
            if on {   // prefill the manual fields from the current zone band
                floorBpmManual = Zones.lowerBpm(zone: bandZone, mhr: vm.mhr)
                ceilingBpmManual = Zones.upperBpm(zone: bandZone, mhr: vm.mhr)
            }
            applySettings()
        }
        .onChange(of: floorBpmManual) { _ in applySettings() }
        .onChange(of: ceilingBpmManual) { _ in applySettings() }
        .onChange(of: useHRR) { _ in applySettings() }
        .onChange(of: voiceEnabled) { _ in applySettings() }
        .onChange(of: voiceId) { _ in applySettings() }
        .onChange(of: adaptiveHRV) { _ in applySettings() }
        .onChange(of: exerciseType) { _ in applySettings() }
        .onChange(of: gpsEnabled) { enabled in
            if enabled { vm.loc.requestAuthorization() }
            applySettings()
        }
        .onChange(of: treadmillMph) { _ in applySettings() }
        .onChange(of: treadmillGrade) { _ in applySettings() }
        .onChange(of: treadmillJogging) { _ in applySettings() }
        .onChange(of: heightIn) { _ in applySettings() }
        .onChange(of: workoutGoalMin) { _ in applySettings() }
        .onChange(of: liveBanner) { _ in applySettings() }
        .onChange(of: zoneAlerts) { _ in applySettings() }
        .onChange(of: useMeasuredMax) { _ in applySettings() }
        .onChange(of: measuredMax) { _ in applySettings() }
    }

    private func applySettings() {
        let override = (useMeasuredMax && measuredMax > 0) ? measuredMax : nil
        let mFloor = customBand ? floorBpmManual : nil
        let mCeil = customBand ? ceilingBpmManual : nil
        vm.apply(age: age, isMale: isMale, weightKg: max(0, weightLbs) * Energy.kgPerLb, restingHR: restingHR,
                 bandZone: bandZone, mhrOverride: override, manualFloor: mFloor, manualCeiling: mCeil,
                 useHRR: useHRR, adaptiveHRV: adaptiveHRV)
        vm.exerciseType = ExerciseType(rawValue: exerciseType) ?? .treadmill
        vm.gpsEnabled = gpsEnabled
        vm.treadmillMph = max(0.1, treadmillMph)
        vm.treadmillGradePct = max(0, treadmillGrade)
        vm.treadmillJogging = treadmillJogging
        vm.heightCm = Double(max(0, heightIn)) * Energy.cmPerInch
        vm.hrm.voiceEnabled = voiceEnabled
        vm.hrm.voiceIdentifier = voiceId
        vm.workoutGoalSec = workoutGoalMin * 60
        vm.liveBannerEnabled = liveBanner
        vm.hrm.alertsUserEnabled = zoneAlerts
        vm.syncLiveActivity()
    }

    private func requestNotifications() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }
}

// MARK: - VO2 Max / max-HR test

struct VO2MaxView: View {
    @ObservedObject var vm: WorkoutViewModel
    @Binding var restingHR: Int
    @Binding var useMeasuredMax: Bool
    @Binding var measuredMax: Int
    @Binding var customBand: Bool
    @Binding var floorBpmManual: Int
    @Binding var ceilingBpmManual: Int

    private var hrMax: Int { vm.peakBpm > 0 ? vm.peakBpm : vm.mhr }
    private var vo2: Double { vm.vo2maxEstimate(usingMax: hrMax) }

    @State private var mode = 0
    @AppStorage("vo2IntervalSec") private var vo2IntervalSec = 30
    @AppStorage("vo2Rounds") private var vo2Rounds = 5

    var body: some View {
        ZStack {
            ZA.ink.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 18) {
                    Picker("", selection: $mode) {
                        Text("Resting").tag(0)
                        Text("Max").tag(1)
                        Text("Threshold").tag(2)
                        Text("Recovery").tag(3)
                    }
                    .pickerStyle(.segmented)
                    .disabled(vm.restingTesting || vm.ownzoneTesting || vm.intervalActive)

                    switch mode {
                    case 0: restingContent
                    case 2: ownzoneContent
                    case 3: recoveryContent
                    default: testContent
                    }
                }
                .padding(18)
            }
        }
        // Resting test finished → adopt it as your resting HR (adaptive Zone 2).
        .onChange(of: vm.restingResult) { v in if v > 0 { restingHR = v } }
    }

    private var ownzoneContent: some View {
        VStack(spacing: 18) {
            Text("Adaptive Threshold (HRV)")
                .font(.title2.bold()).frame(maxWidth: .infinity, alignment: .leading)

            Text("A guided 5-minute ramp that gradually raises your effort — walk → brisk walk → jog → harder run — to walk your heart rate up through your aerobic threshold. The app reads your heart-rate variability and detects the threshold via DFA-α1 (the validated method): α1 dropping through 0.75 marks the top of Zone 2 for today. Keep the last stage a controlled, comfortably-hard run — NOT a sprint (sprinting overshoots the threshold and adds motion noise). You don't need to max out; just climb until it detects the crossing.")
                .font(.footnote).foregroundColor(.secondary)

            HStack(spacing: 10) {
                bigStat(title: "Heart rate", value: vm.bpm.map(String.init) ?? "--",
                        unit: "bpm", color: Color(red: 0.30, green: 0.66, blue: 1.0))
                bigStat(title: "DFA α1",
                        value: vm.ownzoneAlpha1 > 0 ? String(format: "%.2f", vm.ownzoneAlpha1) : "--",
                        unit: "≈0.75", color: .orange)
                bigStat(title: "RMSSD",
                        value: vm.ownzoneRMSSD > 0 ? String(format: "%.0f", vm.ownzoneRMSSD) : "--",
                        unit: "ms", color: .green)
            }

            if vm.ownzoneTesting { ownzoneRunning } else { ownzoneIdle }

            connectOnly

            Text("Needs a strap that sends R-R (HRV) data — most Bluetooth chest straps do. This is an experimental fitness estimate of your aerobic threshold, not a medical measurement.")
                .font(.caption2).foregroundColor(.secondary)
        }
    }

    // Live, staged ramp display while the test runs
    private var ownzoneRunning: some View {
        VStack(spacing: 10) {
            Text("Stage \(vm.ownzoneStageIndex + 1) of \(WorkoutViewModel.ownzoneStages.count)")
                .font(.caption).foregroundColor(.secondary)
            Text(vm.ownzoneStageLabel.uppercased())
                .font(.system(size: 30, weight: .heavy)).foregroundColor(ZA.lime)
            Text("\(WorkoutViewModel.clock(TimeInterval(vm.ownzoneStageRemaining))) left" +
                 (vm.ownzoneNextStageLabel.map { " · next: \($0)" } ?? " · final stage"))
                .font(.caption).foregroundColor(.secondary)

            // Per-stage progress
            ProgressView(value: Double(vm.ownzoneStageSeconds - vm.ownzoneStageRemaining),
                         total: Double(vm.ownzoneStageSeconds)).tint(ZA.lime)

            // Stage segments
            HStack(spacing: 4) {
                ForEach(0..<WorkoutViewModel.ownzoneStages.count, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 3)
                        .fill(i < vm.ownzoneStageIndex ? ZA.lime.opacity(0.5)
                              : (i == vm.ownzoneStageIndex ? ZA.lime : Color.white.opacity(0.15)))
                        .frame(height: 8)
                }
            }

            Text("Total \(WorkoutViewModel.clock(TimeInterval(vm.ownzoneRemaining))) left")
                .font(.caption2).foregroundColor(.secondary)
            if vm.ownzoneThresholdHR > 0 {
                Text("Threshold detected: \(vm.ownzoneThresholdHR) bpm")
                    .font(.subheadline.bold()).foregroundColor(.green)
            }

            Button(role: .destructive) { vm.cancelOwnzoneTest() } label: {
                Label("Stop", systemImage: "stop.circle").frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
        }
    }

    // Pre-test: show the ramp plan + start
    private var ownzoneIdle: some View {
        VStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("The 5-minute ramp").font(.caption.bold())
                ForEach(0..<WorkoutViewModel.ownzoneStages.count, id: \.self) { i in
                    let mins = WorkoutViewModel.ownzoneStages[0..<i].reduce(0) { $0 + $1.seconds } / 60
                    HStack {
                        Text(String(format: "%d:00", mins)).font(.caption.monospacedDigit())
                            .foregroundColor(.secondary).frame(width: 44, alignment: .leading)
                        Text(WorkoutViewModel.ownzoneStages[i].label).font(.caption)
                        Spacer()
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 12).fill(ZA.panel))

            Button { vm.startOwnzoneTest() } label: {
                Label(vm.connected ? "Start guided test" : "Connect strap to start",
                      systemImage: "play.fill").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent).tint(ZA.lime).foregroundColor(ZA.ink).disabled(!vm.connected)

            if vm.ownzoneThresholdHR > 0 {
                VStack(spacing: 8) {
                    Text("Aerobic threshold ≈ \(vm.ownzoneThresholdHR) bpm")
                        .font(.headline).foregroundColor(.green)
                    Button {
                        let top = vm.ownzoneThresholdHR
                        ceilingBpmManual = top
                        floorBpmManual = max(60, top - 15)
                        customBand = true
                    } label: {
                        Label("Use as today's Zone 2 (\(max(60, vm.ownzoneThresholdHR - 15))–\(vm.ownzoneThresholdHR))",
                              systemImage: "lock.fill").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent).tint(.green)
                }
            } else if vm.ownzoneNotReached {
                VStack(alignment: .leading, spacing: 6) {
                    Label("Threshold not reached", systemImage: "exclamationmark.triangle.fill")
                        .font(.headline).foregroundColor(.orange)
                    Text("Your HRV (α1) stayed above 0.75 the whole test — your effort didn't reach your aerobic threshold. Next time, push the final “Harder run” stage genuinely hard so your heart rate climbs past it. You'll hear “Threshold found” when it catches.")
                        .font(.caption).foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color.orange.opacity(0.12)))
            }

        }
    }

    // Connect-only control (no Disconnect on this screen)
    private var connectOnly: some View {
        Group {
            if !vm.connected {
                Button { vm.connect() } label: {
                    Label("Connect strap", systemImage: "antenna.radiowaves.left.and.right")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).tint(ZA.lime).foregroundColor(ZA.ink).disabled(!vm.bluetoothReady)
            }
        }
    }

    private var connectionControls: some View {
        Group {
            if vm.connected {
                Button { vm.disconnectStrap() } label: {
                    Label("Disconnect", systemImage: "xmark.circle").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered).tint(.gray)
            } else {
                Button { vm.connect() } label: {
                    Label("Connect strap", systemImage: "antenna.radiowaves.left.and.right")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).tint(ZA.lime).foregroundColor(ZA.ink)
                .disabled(!vm.bluetoothReady)
            }
        }
    }

    private var restingContent: some View {
        VStack(spacing: 18) {
            Text("Resting Heart Rate")
                .font(.title2.bold()).frame(maxWidth: .infinity, alignment: .leading)

            Text("Measures your resting heart rate — a key marker of fitness and recovery (generally, lower is fitter).")
                .font(.footnote).foregroundColor(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)

            VStack(spacing: 6) {
                Image(systemName: "bed.double.fill").font(.title2).foregroundColor(ZA.lime)
                Text("Lay down, relax, and breathe normally for the full 5 minutes.")
                    .font(.subheadline).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity).padding(14)
            .background(RoundedRectangle(cornerRadius: 14).fill(ZA.panel))

            HStack(spacing: 14) {
                bigStat(title: "Current", value: vm.bpm.map(String.init) ?? "--",
                        unit: "bpm", color: Color(red: 0.30, green: 0.66, blue: 1.0))
                bigStat(title: vm.restingTesting ? "Lowest so far" : "Result",
                        value: restingDisplayValue, unit: "bpm", color: .green)
            }

            if vm.restingTesting {
                VStack(spacing: 4) {
                    Text("Time remaining").font(.caption).foregroundColor(.secondary)
                    Text(WorkoutViewModel.clock(TimeInterval(vm.restingRemaining)))
                        .font(.system(size: 44, weight: .bold, design: .rounded)).monospacedDigit()
                    ProgressView(value: Double(300 - vm.restingRemaining), total: 300).tint(ZA.lime)
                }
                Button(role: .destructive) { vm.cancelRestingTest() } label: {
                    Label("Cancel test", systemImage: "stop.circle").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            } else {
                Button {
                    vm.startRestingTest()
                } label: {
                    Label(vm.connected ? "Start 5-minute test" : "Connect strap to start",
                          systemImage: "play.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).tint(ZA.lime).foregroundColor(ZA.ink)
                .disabled(!vm.connected)

                if vm.restingResult > 0 {
                    Button {
                        restingHR = vm.restingResult
                    } label: {
                        Label("Use \(vm.restingResult) bpm as resting HR", systemImage: "lock.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent).tint(.green)
                }
            }

            Text("Current resting HR setting: \(restingHR) bpm")
                .font(.caption).foregroundColor(.secondary)

            connectionControls

            Text("Your resting HR feeds the VO₂ Max estimate under Tests → Advanced → Max.")
                .font(.caption2).foregroundColor(.secondary)
        }
    }

    private var restingDisplayValue: String {
        if vm.restingTesting { return vm.restingLow > 0 ? "\(vm.restingLow)" : "--" }
        return vm.restingResult > 0 ? "\(vm.restingResult)" : "--"
    }

    private var testContent: some View {
        VStack(spacing: 18) {
            Text("VO₂ Max & Max-HR Test")
                .font(.title2.bold()).frame(maxWidth: .infinity, alignment: .leading)

            Text("Warm up, then push progressively harder to your honest limit. Your highest heart rate is captured below — lock it in as your Max HR to drive your zone alerts.")
                .font(.footnote).foregroundColor(.secondary)

            HStack(spacing: 14) {
                bigStat(title: "Current", value: vm.bpm.map(String.init) ?? "--",
                        unit: "bpm", color: Color(red: 0.30, green: 0.66, blue: 1.0))
                bigStat(title: "Peak this test", value: vm.peakBpm > 0 ? "\(vm.peakBpm)" : "--",
                        unit: "bpm", color: .red)
            }

            VStack(spacing: 6) {
                Text("Estimated VO₂ Max").font(.caption).foregroundColor(.secondary)
                Text(vo2 > 0 ? String(format: "%.1f", vo2) : "--")
                    .font(.system(size: 56, weight: .bold, design: .rounded))
                    .foregroundColor(.green)
                Text("ml/kg/min").font(.caption).foregroundColor(.secondary)
                Text("≈ 15.3 × (Max HR \(hrMax) ÷ Resting HR \(restingHR))")
                    .font(.caption2).foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 18)
            .background(RoundedRectangle(cornerRadius: 16).fill(ZA.panel))

            Stepper("Resting HR: \(restingHR) bpm", value: $restingHR, in: 30...110)
                .padding(.horizontal, 4)

            Button {
                if vm.peakBpm > 0 { measuredMax = vm.peakBpm; useMeasuredMax = true }
            } label: {
                Label(vm.peakBpm > 0 ? "Use \(vm.peakBpm) bpm as my Max HR" : "No peak captured yet",
                      systemImage: "lock.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent).tint(ZA.lime).foregroundColor(ZA.ink).disabled(vm.peakBpm == 0)

            if useMeasuredMax && measuredMax > 0 {
                Text("✓ Zones now use your measured Max HR of \(measuredMax) bpm.")
                    .font(.caption).foregroundColor(.green)
            }

            // Natural flow: after you hit your max and stop, measure the recovery.
            Button {
                vm.startRecoveryTest()
                mode = 3
            } label: {
                Label("Just stopped? Measure recovery →", systemImage: "arrow.down.heart.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent).tint(.green)
            .disabled(!vm.connected || (vm.bpm ?? 0) == 0)

            HStack {
                Button("Reset peak") { vm.resetPeak() }.buttonStyle(.bordered)
                Spacer()
            }

            connectionControls

            Text("VO₂ Max here is a rough estimate from the heart-rate-ratio method, not lab-measured. Push to true max only if you're healthy and cleared to. After your max, hit Measure recovery to capture how fast your heart drops.")
                .font(.caption2).foregroundColor(.secondary)

            Divider().overlay(Color.white.opacity(0.1)).padding(.vertical, 4)
            Text("Interval training").font(.headline)
                .frame(maxWidth: .infinity, alignment: .leading)
            intervalWorkoutCard
            intervalTimerCard
        }
    }

    private var intervalWorkoutCard: some View {
        guideCard(title: "VO₂ intervals", icon: "stopwatch.fill") {
            VStack(alignment: .leading, spacing: 8) {
                Text("Go hard (Zone 4–5, \(Int(Double(vm.mhr)*0.80))–\(vm.mhr) bpm) for the interval below, then ease off and let your heart rate fall back to Zone 2 (≤ \(vm.zone2Ceiling) bpm). If you recover within the interval time, you're ready to add 30 seconds.")
                HStack {
                    Text("Hard interval").font(.subheadline)
                    Spacer()
                    Text(intervalText).font(.title3.bold().monospacedDigit()).foregroundColor(ZA.lime)
                }
                Stepper("Adjust by 30s", value: $vo2IntervalSec, in: 30...900, step: 30)
            }
        }
    }

    private var intervalTimerCard: some View {
        guideCard(title: "Interval timer", icon: "timer") {
            if vm.intervalActive {
                VStack(spacing: 8) {
                    HStack {
                        Text(vm.intervalIsWork ? "GO HARD" : "RECOVER TO ZONE 2")
                            .font(.headline.bold())
                            .foregroundColor(vm.intervalIsWork ? .red : .green)
                        Spacer()
                        Text("Round \(vm.intervalRound)/\(vm.intervalTotalRounds)").font(.subheadline)
                    }
                    if vm.intervalIsWork {
                        Text(WorkoutViewModel.clock(TimeInterval(vm.intervalRemaining)))
                            .font(.system(size: 44, weight: .bold, design: .rounded)).monospacedDigit()
                            .frame(maxWidth: .infinity)
                        Text("Push hard until the timer hits zero.").font(.caption).foregroundColor(.secondary)
                    } else {
                        Text("\(vm.intervalRecoverElapsed)s")
                            .font(.system(size: 44, weight: .bold, design: .rounded)).monospacedDigit()
                            .frame(maxWidth: .infinity).foregroundColor(.green)
                        Text("Ease off — recovering until HR ≤ \(vm.zone2Ceiling). Beat the interval (\(intervalText)).")
                            .font(.caption).foregroundColor(.secondary)
                    }
                    Text("HR \(vm.bpm.map(String.init) ?? "--") bpm")
                        .font(.subheadline.bold()).foregroundColor(.secondary)
                    Button(role: .destructive) { vm.stopIntervals() } label: {
                        Label("Stop", systemImage: "stop.circle").frame(maxWidth: .infinity)
                    }.buttonStyle(.bordered)
                }
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    if vm.intervalHasResult { resultBanner }
                    Stepper("Rounds: \(vo2Rounds)", value: $vo2Rounds, in: 1...20)
                    Text("Each round: \(intervalText) hard, then recover to Zone 2 (≤ \(vm.zone2Ceiling) bpm). Needs the strap connected.")
                        .font(.caption).foregroundColor(.secondary)
                    Button {
                        vm.startIntervals(work: vo2IntervalSec, rounds: vo2Rounds)
                    } label: {
                        Label("Start VO₂ intervals", systemImage: "play.fill").frame(maxWidth: .infinity)
                    }.buttonStyle(.borderedProminent).tint(ZA.lime).foregroundColor(ZA.ink)
                    .disabled(!vm.connected)
                }
            }
        }
    }

    private var resultBanner: some View {
        let ok = vm.intervalRecoveredInTime
        return VStack(alignment: .leading, spacing: 6) {
            Text(ok ? "✓ Recovered in \(vm.intervalLastRecoverSec)s — under your \(intervalText) interval"
                    : "✗ Recovery took \(vm.intervalLastRecoverSec)s — longer than your \(intervalText) interval")
                .font(.subheadline.bold()).foregroundColor(ok ? .green : .orange)
            Text(ok ? "You're ready to step up." : "Keep this interval until you recover in time.")
                .font(.caption).foregroundColor(.secondary)
            if ok {
                Button { vo2IntervalSec = min(900, vo2IntervalSec + 30) } label: {
                    Label("Add 30s to the interval", systemImage: "plus.circle.fill").font(.caption)
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill((ok ? Color.green : Color.orange).opacity(0.15)))
    }

    private var recoveryContent: some View {
        VStack(spacing: 18) {
            Text("Heart-Rate Recovery")
                .font(.title2.bold()).frame(maxWidth: .infinity, alignment: .leading)

            Text("How many beats your heart drops in 60 seconds right after hard effort — a strong fitness marker. Bigger drop = fitter. Go hard, stop, then tap Start the instant you stop and stay still.")
                .font(.footnote).foregroundColor(.secondary)

            HStack(spacing: 14) {
                bigStat(title: vm.recoveryTesting ? "At stop" : "Current",
                        value: vm.recoveryTesting ? "\(vm.recoveryStartHR)" : (vm.bpm.map(String.init) ?? "--"),
                        unit: "bpm", color: Color(red: 0.30, green: 0.66, blue: 1.0))
                bigStat(title: "Recovery (60s)",
                        value: vm.recoveryResult > 0 ? "−\(vm.recoveryResult)" : "--",
                        unit: "bpm", color: .green)
            }

            if vm.recoveryTesting {
                VStack(spacing: 4) {
                    Text("Stay still — measuring").font(.caption).foregroundColor(.secondary)
                    Text(WorkoutViewModel.clock(TimeInterval(vm.recoveryRemaining)))
                        .font(.system(size: 40, weight: .bold, design: .rounded)).monospacedDigit()
                    ProgressView(value: Double(60 - vm.recoveryRemaining), total: 60).tint(ZA.lime)
                    Text("Now: \(vm.bpm.map(String.init) ?? "--") bpm").font(.caption)
                }
                Button(role: .destructive) { vm.cancelRecoveryTest() } label: {
                    Label("Cancel", systemImage: "stop.circle").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            } else {
                Button { vm.startRecoveryTest() } label: {
                    Label(vm.connected ? "Start (I just stopped)" : "Connect strap to start",
                          systemImage: "play.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).tint(ZA.lime).foregroundColor(ZA.ink)
                .disabled(!vm.connected || (vm.bpm ?? 0) == 0)
                if vm.recoveryResult > 0 {
                    Text("Your heart dropped \(vm.recoveryResult) bpm in the first minute.")
                        .font(.caption).foregroundColor(.green)
                }
            }

            connectionControls

            Text("Rough guide: a 1-minute recovery above ~12 bpm is typical; higher is better. Tracked on the Progress trends. Not a medical measurement.")
                .font(.caption2).foregroundColor(.secondary)
        }
    }

    private var intervalText: String {
        String(format: "%d:%02d", vo2IntervalSec / 60, vo2IntervalSec % 60)
    }

    private func guideCard<Content: View>(title: String, icon: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: icon).font(.headline).foregroundColor(ZA.lime)
            content().font(.subheadline)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14).fill(ZA.panel))
    }

    private func bigStat(title: String, value: String, unit: String, color: Color) -> some View {
        VStack(spacing: 2) {
            Text(title).font(.caption).foregroundColor(.secondary)
            Text(value).font(.system(size: 44, weight: .bold, design: .rounded))
                .monospacedDigit().foregroundColor(color)
            Text(unit).font(.caption2).foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 14)
        .background(RoundedRectangle(cornerRadius: 16).fill(ZA.panel))
    }
}

// MARK: - Settings (formula → alert band)

struct SettingsView: View {
    @ObservedObject var vm: WorkoutViewModel
    @ObservedObject var hrm: HeartRateManager
    @ObservedObject var store: WorkoutStore
    @AppStorage("heightIn") private var heightIn = 68
    @Binding var age: Int
    @Binding var isMale: Bool
    @Binding var weightLbs: Double
    @Binding var restingHR: Int
    @Binding var bandZone: Int
    @Binding var customBand: Bool
    @Binding var floorBpmManual: Int
    @Binding var ceilingBpmManual: Int
    @Binding var useHRR: Bool
    @Binding var voiceEnabled: Bool
    @Binding var voiceId: String
    @Binding var liveBanner: Bool
    @Binding var zoneAlerts: Bool
    @Binding var useMeasuredMax: Bool
    @Binding var measuredMax: Int

    @AppStorage("za.profileReviewed") private var reviewed = false
    @State private var showNotifDenied = false
    @State private var exportItems: ExportItems?
    @State private var showCompat = false
    @State private var showZoneChart = false
    @State private var showIslandTest = false
    @State private var islandTestMsg = ""
    @State private var showImporter = false
    @State private var showImportResult = false
    @State private var importMsg = ""
    @AppStorage("healthEnabled") private var healthEnabled = false
    @AppStorage("healthShortcutEnabled") private var healthShortcutEnabled = false

    /// One zone's row in the collapsible chart — live bpm range from the current Max HR.
    private func zoneRow(_ z: Zone) -> some View {
        let lo = Int(Double(vm.mhr) * z.low)
        let hi = Int(Double(vm.mhr) * z.high)
        let current = vm.connected && vm.currentZone == z.id
        return HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 3).fill(z.color).frame(width: 6, height: 32)
            Text("Z\(z.id)").font(.headline).foregroundColor(z.color).frame(width: 30, alignment: .leading)
            VStack(alignment: .leading, spacing: 1) {
                Text(z.name).font(.callout)
                Text("\(Int(z.low * 100))–\(Int(z.high * 100))% of Max").font(.caption2).foregroundColor(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 0) {
                Text("\(lo)–\(hi)").font(.callout.bold().monospacedDigit())
                Text("bpm").font(.caption2).foregroundColor(.secondary)
            }
        }
        .listRowBackground(current ? z.color.opacity(0.18) : Color(white: 0.12))
    }

    private func intRow(_ label: String, value: Binding<Int>, unit: String) -> some View {
        HStack {
            Text(label)
            Spacer()
            NumberField(value: value).frame(width: 72)
            Text(unit).foregroundColor(.secondary)
        }
    }

    /// English voices installed on this device, best quality first.
    private var englishVoices: [AVSpeechSynthesisVoice] {
        AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.hasPrefix("en") }
            .sorted {
                $0.quality.rawValue != $1.quality.rawValue
                    ? $0.quality.rawValue > $1.quality.rawValue   // Premium/Enhanced first
                    : $0.name < $1.name
            }
    }

    private func voiceLabel(_ v: AVSpeechSynthesisVoice) -> String {
        let q = v.quality == .premium ? "Premium" : (v.quality == .enhanced ? "Enhanced" : "Default")
        return "\(v.name) · \(q) (\(v.language))"
    }

    private var voicePicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Voice", selection: $voiceId) {
                Text("System default").tag("")
                ForEach(englishVoices, id: \.identifier) { v in
                    Text(voiceLabel(v)).tag(v.identifier)
                }
            }
            .pickerStyle(.menu)

            Button {
                vm.hrm.voiceIdentifier = voiceId
                vm.hrm.say("This is your zone alert voice. You're in zone two.")
            } label: {
                Label("Preview voice", systemImage: "speaker.wave.2.fill")
            }

            Text("Want more natural voices? Download them in iOS Settings → Accessibility → Spoken Content → Voices → English (look for “Enhanced” or “Premium”). They'll appear in this list.")
                .font(.caption2).foregroundColor(.secondary)
        }
    }

    private var bandFooter: String {
        if customBand {
            return "Alerts if you drop below \(vm.floorBpm) or rise above \(vm.ceilingBpm) bpm."
        }
        let pctLo = Zones.lowerBpm(zone: bandZone, mhr: vm.mhr)
        let pctHi = Zones.upperBpm(zone: bandZone, mhr: vm.mhr)
        let karLo = Zones.lowerBpmHRR(zone: bandZone, mhr: vm.mhr, rest: vm.restingHR)
        let karHi = Zones.upperBpmHRR(zone: bandZone, mhr: vm.mhr, rest: vm.restingHR)
        if useHRR {
            return "Karvonen (Heart-Rate Reserve): Zone \(bandZone) = \(karLo)–\(karHi) bpm, from Max HR \(vm.mhr) and resting HR \(vm.restingHR). (Plain % of Max would be \(pctLo)–\(pctHi).) It accounts for your fitness and shifts as your resting HR changes — run the Resting test to refresh it."
        }
        return "% of Max HR: Zone \(bandZone) = \(pctLo)–\(pctHi) bpm. Switch to Karvonen and it becomes \(karLo)–\(karHi) bpm (factors in your resting HR — usually a better fit)."
    }

    var body: some View {
        NavigationView {
            Form {
                Section("Your profile") {
                    if !reviewed {
                        Text("Check the values below. Your age and profile inform cardio estimates. You can train without entering measurements.")
                            .font(.subheadline).foregroundColor(ZA.muted)
                    }
                    intRow("Age", value: $age, unit: "yrs")
                    Picker("Sex", selection: $isMale) {
                        Text("Male").tag(true); Text("Female").tag(false)
                    }
                    HStack {
                        Text("Weight")
                        Spacer()
                        NumberField(value: Binding(
                            get: { Int(weightLbs.rounded()) },
                            set: { weightLbs = Double($0) }))
                            .frame(width: 72)
                        Text("lbs").foregroundColor(.secondary)
                    }
                    intRow("Height", value: $heightIn, unit: "in")
                    intRow("Resting HR", value: $restingHR, unit: "bpm")
                    if !reviewed {
                        Button("Confirm profile") { reviewed = true }
                            .disabled(age <= 0 || weightLbs <= 0 || heightIn <= 0)
                    }
                }

                RoutineSettings()

                Section {
                    Toggle("Use measured Max HR", isOn: $useMeasuredMax)
                    if useMeasuredMax {
                        intRow("Max HR", value: $measuredMax, unit: "bpm")
                    }
                    DisclosureGroup("Heart-rate zones", isExpanded: $showZoneChart) {
                        ForEach(Array(Zones.all.reversed())) { z in zoneRow(z) }
                    }
                } header: {
                    Text("Max heart rate")
                } footer: {
                    Text(vm.usingMeasuredMax
                         ? "Using your measured Max HR of \(vm.mhr) bpm — every zone above updates live as you change it."
                         : "Formula: 220 − \(age) = \(vm.mhr) bpm. Turn on the toggle (or lock a value from Tests → Advanced) to use a measured max instead. The zones above update live as Max HR changes.")
                }

                Section {
                    Toggle("Set band manually (bpm)", isOn: $customBand)
                    if customBand {
                        intRow("Don't drop below", value: $floorBpmManual, unit: "bpm")
                        intRow("Don't exceed", value: $ceilingBpmManual, unit: "bpm")
                    } else {
                        Picker("Stay in zone", selection: $bandZone) {
                            ForEach(Zones.all) { z in Text("Zone \(z.id) · \(z.name)").tag(z.id) }
                        }
                        Picker("Zone math", selection: $useHRR) {
                            Text("% of Max HR").tag(false)
                            Text("Karvonen (HR Reserve)").tag(true)
                        }
                    }
                } header: {
                    Text("Alert band")
                } footer: {
                    Text(bandFooter)
                }

                Section {
                    HStack {
                        Text("Paired strap").foregroundColor(.secondary)
                        Spacer()
                        Text(hrm.pinnedName ?? "Not paired yet")
                            .bold().foregroundColor(hrm.pinnedName == nil ? .secondary : .primary)
                    }
                    if hrm.connected, let n = hrm.deviceName {
                        Text("Connected to \(n)").font(.caption).foregroundColor(.green)
                    }
                    if hrm.pinnedName != nil {
                        if hrm.pinnedRRSupported {
                            Label("Tested compatible · HR + HRV ✓", systemImage: "checkmark.seal.fill")
                                .font(.caption).foregroundColor(.green)
                        } else {
                            Label("HR ✓ · HRV not confirmed yet", systemImage: "checkmark.circle")
                                .font(.caption).foregroundColor(.secondary)
                        }
                    }
                    Button(role: .destructive) { hrm.forgetDevice() } label: {
                        Label("Forget / re-pair strap", systemImage: "xmark.circle")
                    }
                    .disabled(hrm.pinnedID == nil)
                    Button { showCompat = true } label: {
                        Label(hrm.pinnedID == nil ? "Pair your strap" : "Pair a different strap / scan sensors", systemImage: "dot.radiowaves.left.and.right")
                    }
                    if hrm.demoMode {
                        Button(role: .destructive) { hrm.stopDemo() } label: {
                            Label("Stop demo", systemImage: "stop.circle")
                        }
                    } else {
                        Button { hrm.startDemo() } label: {
                            Label("Demo mode (no strap needed)", systemImage: "play.circle")
                        }
                    }
                } header: {
                    Text("Heart rate strap")
                } footer: {
                    Text("To pair: wet the strap's contacts, put it on, tap Pair your strap, then Use this strap. After that Zone Alert reconnects to that exact strap automatically and ignores every other heart-rate device nearby. Don't pair the strap in iPhone Settings → Bluetooth.")
                }

                Section {
                    Button {
                        let urls = ZoneExport.generate(vm: vm, store: store)
                        if !urls.isEmpty { exportItems = ExportItems(urls: urls) }
                    } label: {
                        Label("Export cardio data", systemImage: "square.and.arrow.up")
                    }
                    Button {
                        showImporter = true
                    } label: {
                        Label("Import cardio backup", systemImage: "square.and.arrow.down")
                    }
                    .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json]) { result in
                        switch result {
                        case .success(let url):
                            let scoped = url.startAccessingSecurityScopedResource()
                            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                            if let data = try? Data(contentsOf: url),
                               let backup = try? JSONDecoder().decode(BackupFile.self, from: data) {
                                let added = store.mergeImported(backup)
                                importMsg = "Restored \(added.workouts) workouts and \(added.measurements) measurements. Entries already on this phone were skipped."
                            } else {
                                importMsg = "Couldn't read that file. Pick the ZoneAlert-Backup.json saved by a previous “Export cardio data”."
                            }
                            showImportResult = true
                        case .failure:
                            break
                        }
                    }
                    .alert("Import all data", isPresented: $showImportResult) {
                        Button("OK", role: .cancel) {}
                    } message: {
                        Text(importMsg)
                    }
                    Toggle("Save workouts to Apple Health", isOn: $healthEnabled)
                        .onChange(of: healthEnabled) { on in
                            if on {
                                vm.health.requestAuth { granted in if !granted { healthEnabled = false } }
                            }
                        }
                    Toggle("Send to Apple Health on Finish (via Shortcut)", isOn: $healthShortcutEnabled)
                    if healthEnabled && healthShortcutEnabled {
                        Text("Both are on — only the direct save is used, so the workout isn't logged twice.")
                            .font(.caption2).foregroundColor(.orange)
                    }
                    Text("Health receives the active-calorie estimate (resting calories removed), not the gross figure.")
                        .font(.caption2).foregroundColor(.secondary)
                    if healthShortcutEnabled {
                        DisclosureGroup("One-time Shortcut setup") {
                            Text("""
                            1. Open the Shortcuts app → ＋ new shortcut.
                            2. Rename it exactly: Log Zone Alert Workout
                            3. Add action “Get Dictionary from Input” (set input to Shortcut Input).
                            4. Add “Get Value for Key” three times: kcal, miles, minutes (each from the Dictionary).
                            5. Add “Adjust Date”: Subtract [minutes value] Minutes from Current Date.
                            6. Add “Log Workout” (Health): Type = your usual exercise, Calories = kcal value, Distance = miles value, Start Time = Adjusted Date, End Time = Current Date.
                            7. Allow Health access when asked. Done — Finish now logs to Health automatically.
                            """)
                            .font(.caption)
                            .foregroundColor(.secondary)
                        }
                    }
                } header: {
                    Text("Data")
                } footer: {
                    Text("The backup includes cardio records, measurements and weight history. Strength logs, walk tests and shopping checkmarks stay on this device and aren’t included. Use the signed app for Apple Health or use the Shortcut option.")
                }

                Section("About") {
                    HStack {
                        Text("Version").foregroundColor(.secondary)
                        Spacer()
                        Text("\(AppInfo.version) (build \(AppInfo.build))").bold().monospacedDigit()
                    }
                }

                Section {
                    Text("Zone Alert is a fitness training aid, not a medical device. It does not diagnose, treat, cure, or monitor any medical condition, and its heart-rate, VO₂, threshold, and calorie figures are estimates. Consult a physician before beginning intense exercise or relying on any reading. Stop exercising and seek help if you feel chest pain, dizziness, or faintness.")
                        .font(.caption2).foregroundColor(.secondary)
                } header: {
                    Text("Health & safety")
                }

                Section {
                    HStack {
                        Text("Stay between").foregroundColor(.secondary)
                        Spacer()
                        Text("\(vm.floorBpm)–\(vm.ceilingBpm) bpm").bold()
                    }
                    HStack {
                        Text("Notifications").foregroundColor(.secondary)
                        Spacer()
                        Text(vm.notifStatus)
                            .foregroundColor(vm.notifStatus == "On" ? .green : .orange)
                    }
                    Toggle("Zone alerts (buzz + banner)", isOn: $zoneAlerts)
                    Toggle("Speak alerts (voice cues)", isOn: $voiceEnabled)
                    if voiceEnabled { voicePicker }
                    Toggle("Dynamic Island / Lock Screen heart rate", isOn: $liveBanner)
                    Button {
                        vm.runTestAlert(onDenied: { showNotifDenied = true })
                    } label: {
                        Label("Test alert (buzz + banner)", systemImage: "bell.badge")
                    }
                    Button {
                        vm.hrm.scheduleBackgroundTest()
                    } label: {
                        Label("Test background alert (lock screen in 6s)", systemImage: "lock.iphone")
                    }
                    Button {
                        vm.liveActivity.runTest { msg in
                            islandTestMsg = msg
                            showIslandTest = true
                        }
                    } label: {
                        Label("Test Dynamic Island (15s)", systemImage: "waveform")
                    }
                    .alert("Dynamic Island test", isPresented: $showIslandTest) {
                        Button("OK", role: .cancel) {}
                    } message: {
                        Text(islandTestMsg)
                    }
                } header: {
                    Text("Your target band")
                } footer: {
                    Text("Zone alerts and the Dynamic Island display are independent — turn either on or off without affecting the other. Tip: tap the background test, then immediately lock your phone — a banner should appear in ~6 seconds. While a strap is connected (or Demo mode is on), Zone Alert keeps running in the background so zone alerts reach you with the screen locked.")
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") {
                        UIApplication.shared.sendAction(
                            #selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(ZA.ink)
            .navigationTitle("Settings")
            .onAppear { vm.refreshNotifStatus() }
            .alert("Turn on notifications", isPresented: $showNotifDenied) {
                Button("Open Settings") { vm.openSystemSettings() }
                Button("Cancel", role: .cancel) { }
            } message: {
                Text("Notifications are turned off for Zone Alert, so zone alerts can't show. Open Settings → Notifications → allow them, then try the test again.")
            }
            .sheet(item: $exportItems) { ActivityView(items: $0.urls) }
            .sheet(isPresented: $showCompat) {
                CompatView(hrm: hrm)
            }
        }
    }
}

// MARK: - Progress (daily / weekly)

/// Manually log a workout you did without the strap (e.g. your Health app or the
/// treadmill recorded it). Saves a normal WorkoutRecord into history.
struct ManualWorkoutSheet: View {
    @ObservedObject var store: WorkoutStore
    @Environment(\.dismiss) private var dismiss

    @AppStorage("age") private var age = 40
    @AppStorage("useMeasuredMax") private var useMeasuredMax = true
    @AppStorage("measuredMax") private var measuredMax = 190

    @State private var date = Date()
    @State private var minutes = 45
    @State private var distance = ""
    @State private var calories = ""
    @State private var avgBpm = ""
    @State private var peakBpm = ""
    @State private var type = ExerciseType.treadmill.rawValue

    private var mhr: Int { (useMeasuredMax && measuredMax > 0) ? measuredMax : max(1, 220 - age) }

    var body: some View {
        NavigationView {
            Form {
                Section("When") {
                    DatePicker("Date & time", selection: $date)
                }
                Section("Workout") {
                    Picker("Exercise", selection: $type) {
                        ForEach(ExerciseType.allCases) { t in Text(t.rawValue).tag(t.rawValue) }
                    }
                    Stepper("Duration: \(minutes) min", value: $minutes, in: 1...600)
                    field("Distance (mi)", $distance)
                    field("Calories (kcal)", $calories)
                    field("Avg HR (bpm)", $avgBpm)
                    field("Peak HR (bpm)", $peakBpm)
                }
                Section {
                    Text("For a workout you did without recording live — copy the numbers from your Health app or the treadmill. Blank fields save as 0. If you enter an average HR, the whole workout counts toward that zone.")
                        .font(.caption).foregroundColor(.secondary)
                }
            }
            .navigationTitle("Add workout")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save(); dismiss() } }
            }
        }
    }

    private func field(_ label: String, _ text: Binding<String>) -> some View {
        HStack {
            Text(label)
            Spacer()
            TextField("0", text: text)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .frame(width: 90)
        }
    }

    private func save() {
        let dur = TimeInterval(minutes * 60)
        let avg = Int(Double(avgBpm) ?? 0)
        var tz = [Double](repeating: 0, count: 6)
        if avg > 0 {
            let z = min(max(Zones.zone(forBpm: avg, mhr: mhr), 0), 5)
            tz[z] = dur
        }
        let rec = WorkoutRecord(date: date, duration: dur,
                                distanceMiles: Double(distance) ?? 0,
                                calories: Double(calories) ?? 0,
                                avgBpm: avg,
                                peakBpm: Int(Double(peakBpm) ?? 0) == 0 ? avg : Int(Double(peakBpm) ?? 0),
                                timeInZone: tz,
                                exerciseType: type)
        store.add(rec)
    }
}

/// Text buffers let the user clear a field while typing without losing its stored value.
/// An unrelated correction must preserve fractional seconds and the original precision.
private struct CardioFields: Equatable {
    let id: UUID
    var date: Date
    var type: String
    var minutes: String
    var seconds: String
    var distance: String
    var calories: String
    var average: String
    var peak: String

    init(_ record: WorkoutRecord) {
        id = record.id
        date = record.date
        type = record.exerciseType ?? ExerciseType.treadmill.rawValue
        minutes = String(Int(record.duration) / 60)
        seconds = String(format: "%02d", Int(record.duration) % 60)
        distance = String(format: "%.2f", record.distanceMiles)
        calories = String(Int(record.calories))
        average = String(record.avgBpm)
        peak = String(record.peakBpm)
    }

    var duration: Double? {
        guard let m = Int(minutes), (0...10080).contains(m),
              let s = Int(seconds), (0...59).contains(s), m + s > 0 else { return nil }
        return Double(m * 60 + s)
    }

    private func number(_ field: String) -> Double? {
        guard let value = Double(field.replacingOccurrences(of: ",", with: ".")),
              value.isFinite, (0...10_000_000).contains(value) else { return nil }
        return value
    }
    var miles: Double? { number(distance) }
    var kcal: Double? { number(calories) }
    var issue: String? {
        guard duration != nil else { return "Enter a duration above zero with 0–59 seconds." }
        guard miles != nil, kcal != nil else { return "Enter distance and calories. Use 0 if unknown." }
        guard let avg = Int(average), let high = Int(peak),
              (0...999).contains(avg), (0...999).contains(high), high == 0 || high >= avg else {
            return "Enter whole heart rates with peak at least average. Use 0 if unknown."
        }
        return nil
    }
}

private struct CardioDraft {
    let original: CardioFields
    var values: CardioFields
    var fillNote = ""
    var filledZones: [Double]?
    var filledDuration: Double?

    init(_ record: WorkoutRecord) {
        let initial = CardioFields(record)
        original = initial
        values = initial
    }

    var timeChanged: Bool {
        values.minutes != original.minutes || values.seconds != original.seconds
    }

    mutating func completePartial(_ record: WorkoutRecord, using history: [WorkoutRecord]) {
        guard let target = values.duration, target > record.duration else { return }
        let source: WorkoutRecord
        if record.duration >= 300 && record.calories > 0 {
            source = record
            fillNote = "Estimated from this workout. Review the scaled values before saving."
        } else if let ref = history.first(where: { $0.id != record.id && $0.duration >= 600 }) {
            source = ref
            if Int(values.average) == 0 { values.average = String(ref.avgBpm) }
            if Int(values.peak) == 0 { values.peak = String(ref.peakBpm) }
            fillNote = "Estimated using the workout on \(ref.date.formatted(date: .abbreviated, time: .omitted))."
        } else {
            fillNote = "No full session available. Enter the values by hand."
            return
        }
        // Always start from the original rates. Tapping Estimate twice cannot double the workout.
        let factor = target / source.duration
        values.distance = String(format: "%.2f", source.distanceMiles * factor)
        values.calories = String(format: "%.0f", source.calories * factor)
        filledZones = source.timeInZone.map { $0 * factor }
        filledDuration = target
    }

    func corrected(_ record: WorkoutRecord) -> WorkoutRecord? {
        guard original == CardioFields(record), values.issue == nil,
              let duration = values.duration, let distance = values.miles, let calories = values.kcal,
              let avg = Int(values.average), let peak = Int(values.peak),
              filledDuration == nil || filledDuration == duration else { return nil }
        var r = record
        r.date = values.date
        if values.type != original.type { r.exerciseType = values.type }
        if timeChanged { r.duration = duration }
        if values.distance != original.distance { r.distanceMiles = distance }
        if values.calories != original.calories { r.calories = calories }
        r.avgBpm = avg
        r.peakBpm = peak
        let kcalScale = record.calories > 0 ? r.calories / record.calories : 1
        let timeScale = record.duration > 0 ? r.duration / record.duration : 1
        r.activeCalories = record.activeCalories.map { $0 * kcalScale }
        r.treadmillCalories = record.treadmillCalories.map { $0 * timeScale }
        r.treadmillActiveCalories = record.treadmillActiveCalories.map { $0 * timeScale }
        // Preserve measured time when extending a session by hand. Only Estimate fills gaps.
        let coverageScale = filledZones == nil ? min(1, timeScale) : timeScale
        r.hrTrackedSeconds = record.hrTrackedSeconds.map { $0 * coverageScale }
        r.hrInterpolatedSeconds = record.hrInterpolatedSeconds.map { $0 * coverageScale }
        r.timeInZone = filledZones ?? record.timeInZone.map { $0 * coverageScale }
        return r
    }
}

struct ProgressTabView: View {
    @ObservedObject var store: WorkoutStore
    @State private var showAdd = false
    @State private var drafts: [UUID: CardioDraft] = [:]

    var body: some View {
        ZStack {
            ZA.ink.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 16) {
                    HStack {
                        Text("Progress").font(.system(.largeTitle, design: .rounded).bold())
                        Spacer()
                        Button { showAdd = true } label: {
                            Label("Add", systemImage: "plus.circle.fill")
                                .font(.subheadline.bold())
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    LiftHistory()

                    Text("Cardio").font(.title2.bold()).frame(maxWidth: .infinity, alignment: .leading)
                    DayReviewView(store: store)

                    HStack(spacing: 14) {
                        totalsCard(title: "Today", t: store.todayTotals)
                        totalsCard(title: "This week", t: store.weekTotals)
                    }

                    weeklyChart

                    EnergyCheckCard(store: store)

                    if !store.series("resting").isEmpty || !store.series("ownzone").isEmpty || !store.series("recovery").isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Trends").font(.headline)
                            if !store.series("resting").isEmpty {
                                TrendChart(title: "Resting HR",
                                           points: store.series("resting"), color: .green)
                            }
                            if !store.series("ownzone").isEmpty {
                                TrendChart(title: "Aerobic threshold",
                                           points: store.series("ownzone"), color: .orange)
                            }
                            if !store.series("recovery").isEmpty {
                                TrendChart(title: "HR recovery (60s drop)",
                                           points: store.series("recovery"), color: .mint)
                            }
                        }
                    }

                    if store.records.isEmpty {
                        Text("Tap Finish in Cardio to save your first session here.")
                            .font(.caption).foregroundColor(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)
                    } else {
                        LazyVStack(alignment: .leading, spacing: 12) {
                            Text("Saved cardio").font(.headline)
                            Text("Tap a value and save the row. Increase the duration to estimate a missed start.")
                                .font(.subheadline).foregroundColor(ZA.muted)
                            ForEach(store.records) { record in
                                SavedCardioRow(record: record, store: store, drafts: $drafts)
                            }
                        }
                    }
                }
                .padding(18)
            }
        }
        .sheet(isPresented: $showAdd) { ManualWorkoutSheet(store: store) }
        .scrollDismissesKeyboard(.interactively)
    }

    private func totalsCard(title: String, t: ProgressTotals) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.subheadline.bold()).foregroundColor(ZA.lime)
            row("Workouts", "\(t.count)")
            row("Time", WorkoutViewModel.clock(t.duration))
            row("Distance", String(format: "%.2f mi", t.miles))
            row("Calories (est.)", "~\(Int(t.calories)) kcal")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14).fill(ZA.panel))
    }

    private func row(_ k: String, _ v: String) -> some View {
        HStack {
            Text(k).font(.caption).foregroundColor(.secondary)
            Spacer()
            Text(v).font(.callout.bold().monospacedDigit())
        }
    }

    private var weeklyChart: some View {
        let data = store.last7DaysMinutes()
        let maxV = max(data.map { $0.minutes }.max() ?? 1, 1)
        return VStack(alignment: .leading, spacing: 8) {
            Text("Last 7 days (minutes)").font(.caption).foregroundColor(.secondary)
            HStack(alignment: .bottom, spacing: 10) {
                ForEach(data.indices, id: \.self) { i in
                    let d = data[i]
                    VStack(spacing: 4) {
                        Text(d.minutes > 0 ? "\(Int(d.minutes))" : "")
                            .font(.caption2).foregroundColor(.secondary)
                        RoundedRectangle(cornerRadius: 4)
                            .fill(ZA.lime.opacity(d.minutes > 0 ? 0.9 : 0.25))
                            .frame(height: max(4, CGFloat(d.minutes / maxV) * 110))
                        Text(d.label).font(.caption2).foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 150)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14).fill(ZA.panel))
    }

}

/// A small line chart of a measurement series over time (resting HR / threshold).
struct TrendChart: View {
    let title: String
    let points: [Measurement]   // oldest → newest
    let color: Color

    var body: some View {
        let vals = points.map { Double($0.bpm) }
        let minV = vals.min() ?? 0
        let maxV = vals.max() ?? 1
        let range = max(maxV - minV, 1)
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).font(.subheadline.bold())
                Spacer()
                if let last = points.last { Text("\(last.bpm) bpm").bold().foregroundColor(color) }
            }
            if vals.count > 1, let first = vals.first, let last = vals.last {
                let delta = Int(last - first)
                Text("\(delta >= 0 ? "▲" : "▼") \(abs(delta)) bpm over \(vals.count) tests")
                    .font(.caption2).foregroundColor(.secondary)
            } else {
                Text("Run more tests to see the trend").font(.caption2).foregroundColor(.secondary)
            }
            GeometryReader { geo in
                let w = geo.size.width, h = geo.size.height
                ZStack {
                    Path { p in
                        for (i, v) in vals.enumerated() {
                            let x = vals.count > 1 ? w * CGFloat(i) / CGFloat(vals.count - 1) : w / 2
                            let y = h - CGFloat((v - minV) / range) * h
                            if i == 0 { p.move(to: CGPoint(x: x, y: y)) }
                            else { p.addLine(to: CGPoint(x: x, y: y)) }
                        }
                    }
                    .stroke(color, style: StrokeStyle(lineWidth: 2, lineJoin: .round))
                    ForEach(vals.indices, id: \.self) { i in
                        let x = vals.count > 1 ? w * CGFloat(i) / CGFloat(vals.count - 1) : w / 2
                        let y = h - CGFloat((vals[i] - minV) / range) * h
                        Circle().fill(color).frame(width: 5, height: 5).position(x: x, y: y)
                    }
                }
            }
            .frame(height: 90)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14).fill(ZA.panel))
    }
}

/// Drafts live in Progress, keyed by record ID, so scrolling and reordering keep changes on
/// the right row. Save updates the existing WorkoutRecord and the existing export pipeline.
private struct SavedCardioRow: View {
    let record: WorkoutRecord
    @ObservedObject var store: WorkoutStore
    @Binding var drafts: [UUID: CardioDraft]
    @State private var confirmDelete = false
    @Environment(\.dynamicTypeSize) private var size
    @FocusState private var focus: String?

    private var current: CardioDraft { drafts[record.id] ?? CardioDraft(record) }
    private var issue: String? {
        if current.original != CardioFields(record) { return "This record changed. Cancel to load the latest values." }
        if let scaled = current.filledDuration, scaled != current.values.duration {
            return "Duration changed. Estimate again or cancel to start over."
        }
        return current.values.issue
    }

    private func binding<T>(_ key: WritableKeyPath<CardioFields, T>) -> Binding<T> {
        Binding(get: { current.values[keyPath: key] }, set: { value in
            var draft = current
            draft.values[keyPath: key] = value
            drafts[record.id] = draft.values == draft.original && draft.filledZones == nil ? nil : draft
        })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Picker("Activity", selection: binding(\.type)) {
                    ForEach(ExerciseType.allCases) { t in Text(t.rawValue).tag(t.rawValue) }
                    if let type = record.exerciseType, ExerciseType(rawValue: type) == nil {
                        Text(type).tag(type)
                    }
                }.pickerStyle(.menu).labelsHidden().tint(ZA.lime)
                Spacer()
                Button(role: .destructive) { confirmDelete = true } label: {
                    Image(systemName: "trash").frame(width: 44, height: 44)
                }
                .accessibilityLabel("Delete this cardio session")
                .confirmationDialog("Delete this cardio session?", isPresented: $confirmDelete, titleVisibility: .visible) {
                    Button("Delete workout", role: .destructive) {
                        drafts[record.id] = nil
                        store.delete(record)
                    }
                }
            }
            DatePicker("Date and time", selection: binding(\.date))
                .datePickerStyle(.compact).labelsHidden()
            LazyVGrid(columns: [GridItem(.adaptive(minimum: size.isAccessibilitySize ? 170 : 86), spacing: 10)],
                      alignment: .leading, spacing: 10) {
                field("Minutes", \.minutes)
                field("Seconds", \.seconds)
                field("Miles", \.distance, decimal: true)
                field("Calories", \.calories, decimal: true)
                field("Avg bpm", \.average)
                field("Peak bpm", \.peak)
            }
            if drafts[record.id] != nil {
                actions
            } else {
                if let active = record.activeCalories {
                    Text("~\(Int(active)) active kcal").font(.caption).foregroundColor(ZA.muted)
                }
                if let treadmill = record.treadmillCalories {
                    Text("~\(Int(treadmill)) kcal by speed and grade").font(.caption).foregroundColor(ZA.muted)
                }
            }
        }
        .studioTile()
    }

    @ViewBuilder private var actions: some View {
        if let seconds = current.values.duration, seconds > record.duration, current.timeChanged {
            Button {
                focus = nil
                var draft = current
                draft.completePartial(record, using: store.records)
                drafts[record.id] = draft
            } label: {
                Label("Estimate missing distance, calories and zone time", systemImage: "wand.and.stars")
                    .font(.subheadline).multilineTextAlignment(.leading)
            }
            if !current.fillNote.isEmpty {
                Text(current.fillNote).font(.footnote).foregroundColor(ZA.muted)
            }
        }
        if let issue {
            Text(issue).foregroundColor(ZA.orange).font(.footnote)
        }
        HStack {
            Button("Cancel") { focus = nil; drafts[record.id] = nil }
                .foregroundColor(ZA.muted).frame(minWidth: 76, minHeight: 44)
            Button("Save") {
                guard let corrected = current.corrected(record) else { return }
                focus = nil
                drafts[record.id] = nil
                store.update(corrected)
            }
            .buttonStyle(StudioCTA())
            .disabled(issue != nil)
        }
    }

    private func field(_ label: String, _ key: WritableKeyPath<CardioFields, String>,
                       decimal: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.caption.bold()).foregroundColor(ZA.muted)
            TextField("0", text: binding(key))
                .keyboardType(decimal ? .decimalPad : .numberPad).focused($focus, equals: label)
                .textFieldStyle(.plain).monospacedDigit()
                .frame(maxWidth: .infinity, minHeight: 44).padding(.horizontal, 8)
                .background(ZA.raised, in: RoundedRectangle(cornerRadius: 10))
                .accessibilityLabel(label)
        }
    }
}

#Preview {
    ContentView()
}
