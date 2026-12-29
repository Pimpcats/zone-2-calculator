import SwiftUI
import StoreKit

/// The workout timer and strap keep running in the existing shared view model.
struct WorkoutView: View {
    @ObservedObject var vm: WorkoutViewModel
    @ObservedObject var store: WorkoutStore
    @ObservedObject private var strap: HeartRateManager
    var onFinish: (TimeInterval) -> Void = { _ in }

    @Environment(\.requestReview) private var requestReview
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var savedFlash = false
    @AppStorage("za.zoneTwoFocus") private var zoneTwoFocus = false
    @State private var showReset = false
    @State private var showDisconnect = false
    @AppStorage("reviewAsked") private var reviewAsked = false
    @AppStorage("healthEnabled") private var healthEnabled = false
    @AppStorage("healthShortcutEnabled") private var healthShortcutEnabled = false
    @AppStorage("adaptiveHRV") private var adaptiveHRV = false
    @AppStorage("exerciseType") private var exerciseType = ExerciseType.treadmill.rawValue
    @AppStorage("gpsEnabled") private var gpsEnabled = false
    @AppStorage("treadmillMph") private var treadmillMph: Double = 3.0
    @AppStorage("treadmillGrade") private var treadmillGrade: Double = 0
    @AppStorage("treadmillJogging") private var treadmillJogging = false
    @AppStorage("workoutGoalMin") private var workoutGoalMin = 30

    init(vm: WorkoutViewModel, store: WorkoutStore, onFinish: @escaping (TimeInterval) -> Void = { _ in }) {
        self.vm = vm
        self.store = store
        self.strap = vm.hrm
        self.onFinish = onFinish
    }

    private var activity: ExerciseType { ExerciseType(rawValue: exerciseType) ?? .treadmill }
    private var testing: Bool { vm.restingTesting || vm.recoveryTesting || vm.ownzoneTesting || vm.intervalActive }
    private var liveBPM: Int? {
        guard strap.connected, let bpm = vm.bpm, HRAccumulator.validBpm.contains(bpm) else { return nil }
        return vm.active && vm.liveRun.zone == nil ? nil : bpm
    }
    private var activeZone: Int {
        guard vm.active, liveBPM != nil else { return -1 }
        return vm.liveRun.zone ?? -1
    }
    private var alertTitle: String {
        if vm.usingManualBand { return "Custom alert" }
        if vm.usingAdaptiveBand { return "Adaptive alert" }
        return vm.validReserve ? "HR reserve alert" : "Alert range"
    }
    private var low: Bool { vm.active && (liveBPM ?? Int.max) < vm.floorBpm }
    private var high: Bool { vm.active && (liveBPM ?? 0) > vm.ceilingBpm }
    private var targetTint: Color { high ? ZA.orange : (low ? ZA.lilac : ZA.lime) }
    private var targetSeconds: Int { max(1, workoutGoalMin * 60) }
    private var remaining: Int { max(0, targetSeconds - Int(vm.duration)) }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    heading
                    dashboard
                    zoneBars
                    setup
                    ProfileReminder()
                    metrics
                    charts
                    advanced
                    Text("Zone Alert  ·  v\(AppInfo.version)")
                        .font(.caption).foregroundColor(ZA.muted)
                        .frame(maxWidth: .infinity)
                }
                .padding(.horizontal, 18).padding(.vertical, 14)
            }
            controls
        }
        .background(ZA.ink.ignoresSafeArea())
        .tint(ZA.lime)
        .onChange(of: workoutGoalMin) { goal in
            if goal * 60 > Int(vm.duration) { vm.goalReached = false }
        }
        .overlay(alignment: .top) {
            if savedFlash {
                Label("Saved to Progress", systemImage: "checkmark.circle.fill")
                    .font(.subheadline.bold()).foregroundColor(.black)
                    .padding(.horizontal, 18).padding(.vertical, 12)
                    .background(ZA.lime, in: Capsule()).padding(.top, 12)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .allowsHitTesting(false)
            }
        }
    }

    private var heading: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
        return VStack(alignment: .leading, spacing: 6) {
            layout {
                Text("Cardio").font(.system(.largeTitle, design: .rounded).bold())
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button {
                    if strap.connected { showDisconnect = true } else { vm.connect() }
                } label: {
                    Label(strap.demoMode ? "Demo" : (strap.connected ? "Connected" : "Connect strap"),
                          systemImage: strap.connected ? "heart.fill" : "antenna.radiowaves.left.and.right")
                    .font(.subheadline.bold())
                    .foregroundColor(strap.demoMode ? ZA.orange : ZA.lime)
                    .padding(.horizontal, 13).frame(minHeight: 44)
                    .background(ZA.panel, in: Capsule())
                }
                .disabled(!strap.bluetoothReady && !strap.connected)
                .confirmationDialog("Disconnect heart-rate sensor?", isPresented: $showDisconnect, titleVisibility: .visible) {
                    Button(strap.demoMode ? "Stop demo" : "Disconnect", role: .destructive) {
                        if strap.demoMode { strap.stopDemo() } else { vm.disconnectStrap() }
                    }
                }
            }
            if strap.demoMode {
                Text("Demo mode uses simulated readings.").foregroundColor(ZA.orange).font(.footnote)
            } else if !["Idle", "Disconnected", "Demo stopped"].contains(strap.statusText) {
                Text(strap.statusText).font(.footnote).foregroundColor(ZA.muted)
            }
        }
    }

    private var dashboard: some View {
        let layout = typeSize.isAccessibilitySize ?
            AnyLayout(VStackLayout(spacing: 18)) : AnyLayout(HStackLayout(spacing: 14))
        return VStack(spacing: 14) {
            layout {
                dial
                pulse
            }
            Divider()
            HStack {
                Label(alertTitle, systemImage: "heart.text.square")
                    .foregroundColor(ZA.muted)
                Spacer()
                Text(vm.zones.label(vm.targetZone) + " bpm")
                    .fontWeight(.bold).monospacedDigit().foregroundColor(targetTint)
            }.font(.subheadline)
        }
        .padding(16)
        .background(
            LinearGradient(colors: [targetTint.opacity(0.09), ZA.panel], startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .background(ZA.panel, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous)
            .stroke(targetTint.opacity(low || high ? 0.88 : 0.12), lineWidth: low || high ? 2 : 1))
    }

    private var dial: some View {
        let progress = min(1.0, max(0.0, vm.duration / Double(targetSeconds)))
        return ZStack {
            Circle().stroke(Color.white.opacity(0.10), lineWidth: 8)
            Circle().trim(from: 0, to: CGFloat(progress))
                .stroke(ZA.lime, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Circle().inset(by: 10).stroke(Color.white.opacity(0.24), style: StrokeStyle(lineWidth: 4, dash: [1, 7]))
            VStack(spacing: 4) {
                Text(vm.active ? "Elapsed" : (vm.duration > 0 ? "Paused" : "Ready"))
                    .font(.caption.bold()).foregroundColor(ZA.muted).lineLimit(1)
                Text(time(Int(vm.duration)))
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.44)
                Text(remaining == 0 ? "Goal met" : "\(time(remaining)) left")
                    .font(.caption.bold()).monospacedDigit().foregroundColor(ZA.lime)
                    .lineLimit(1).minimumScaleFactor(0.6)
            }
            .padding(.horizontal, 19)
        }
        .aspectRatio(1, contentMode: .fit)
        .frame(maxWidth: typeSize.isAccessibilitySize ? 216 : 168)
        .padding(4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Elapsed time")
        .accessibilityValue("\(Int(vm.duration) / 60) minutes, \(Int(vm.duration) % 60) seconds of \(workoutGoalMin) minutes")
    }

    private func time(_ seconds: Int) -> String {
        if seconds >= 3600 { return WorkoutViewModel.clock(TimeInterval(seconds)) }
        return String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }

    private var pulse: some View {
        VStack(alignment: .leading, spacing: 5) {
            Label("Heart rate", systemImage: "heart.fill")
                .font(.caption.bold()).foregroundColor(ZA.muted)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(liveBPM.map(String.init) ?? "—")
                    .font(.system(size: 50, weight: .heavy, design: .rounded))
                    .lineLimit(1).minimumScaleFactor(0.5).monospacedDigit()
                Text("bpm").font(.caption.bold()).foregroundColor(ZA.muted)
            }
            if liveBPM != nil {
                let zone = Zones.meta(vm.currentZone)
                Text(vm.currentZone > 0 ? "Zone \(vm.currentZone) · \(zone.name)" : zone.name)
                    .font(.caption.bold()).foregroundColor(zone.color)
                if vm.active {
                    Text(high ? "Above target" : (low ? "Below target" : "In range"))
                        .font(.subheadline.bold()).foregroundColor(targetTint)
                }
            } else {
                Text(strap.connected ? "Waiting for a reading" : "Strap optional")
                    .font(.footnote).foregroundColor(ZA.muted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var setup: some View {
        VStack(alignment: .leading, spacing: 7) {
            Menu {
                Picker("Activity", selection: $exerciseType) {
                    ForEach(ExerciseType.allCases) { type in
                        Label(type.rawValue, systemImage: type.icon).tag(type.rawValue)
                    }
                }
            } label: {
                HStack {
                    Label(activity.rawValue, systemImage: activity.icon)
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down").font(.footnote.bold())
                }
                .frame(minHeight: 44).font(.headline).foregroundColor(ZA.lime)
            }
            Divider()
            Stepper(value: $workoutGoalMin, in: 5...300, step: 5) {
                setting("Goal", "\(workoutGoalMin) min")
            }
            switch activity.distanceSource {
            case .speed:
                Stepper(value: $treadmillMph, in: 0.5...30, step: 0.1) {
                    setting("Speed", String(format: "%.1f mph", treadmillMph))
                }
                if activity == .treadmill {
                    Stepper(value: $treadmillGrade, in: 0...20, step: 0.5) {
                        setting("Incline", String(format: "%.1f%%", treadmillGrade))
                    }
                    if treadmillMph >= Energy.jogMinMph && treadmillMph < Energy.runMinMph {
                        Toggle("Jogging at this speed", isOn: $treadmillJogging).font(.subheadline)
                    }
                }
                Text(activity == .treadmill
                     ? "Set the treadmill yourself. Match these values to the display for distance and calorie estimates."
                     : "Match the bike’s speed for distance and pace.")
                    .font(.footnote).foregroundColor(ZA.muted)
            case .gps:
                Toggle("Track distance with GPS", isOn: $gpsEnabled)
                    .onChange(of: gpsEnabled) { enabled in
                        if enabled { vm.loc.requestAuthorization() }
                    }
                Text(gpsEnabled ? "GPS measures your distance and pace." : "Turn on GPS for distance and pace.")
                    .font(.footnote).foregroundColor(ZA.muted)
            case .none:
                Text("This activity tracks time, heart rate and estimated calories.")
                    .font(.footnote).foregroundColor(ZA.muted)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .background(ZA.panel, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func setting(_ label: String, _ value: String) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                Text(label).foregroundColor(ZA.muted)
                Spacer(minLength: 6)
                Text(value).bold().monospacedDigit()
            }.lineLimit(1)
            VStack(alignment: .leading) {
                Text(label).foregroundColor(ZA.muted)
                Text(value).bold().monospacedDigit()
            }
        }
        .padding(.trailing, 6).frame(minHeight: 44)
    }

    private var metrics: some View {
        let distanceTracked = activity.distanceSource == .speed || (activity.distanceSource == .gps && gpsEnabled)
        let columns = Array(repeating: GridItem(.flexible(), alignment: .leading), count: typeSize.isAccessibilitySize ? 1 : 2)
        return LazyVGrid(columns: columns, alignment: .leading, spacing: 16) {
            if distanceTracked {
                metric("Distance", String(format: "%.2f mi", vm.distanceMiles))
                metric("Pace", WorkoutViewModel.pace(vm.paceSecPerMile) + " / mi")
            }
            metric("Average heart rate", vm.avgBpm > 0 ? "\(vm.avgBpm) bpm" : "—")
            if vm.duration > 0 {
                metric("HR measured", "\(Int((vm.hrCoverage.measured * 100).rounded()))%")
                metric("Estimated gaps", WorkoutViewModel.clock(vm.hrInterpolatedSeconds))
                metric("Missing signal", WorkoutViewModel.clock(vm.hrMissingSeconds))
            }
            metric("HR calories · est.", vm.avgBpm > 0 ? "\(Int(vm.calories)) kcal" : "—")
        }
        .padding(.horizontal, 6)
    }

    private func metric(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.caption).foregroundColor(ZA.muted)
            Text(value).font(.system(.title3, design: .rounded).bold()).monospacedDigit()
        }.accessibilityElement(children: .combine)
    }

    private var zoneBars: some View {
        VStack(alignment: .leading, spacing: 10) {
            if vm.ledger.changedScale {
                Text("Range changed. Earlier minutes keep their original zones.")
                    .font(.caption).foregroundColor(ZA.muted)
            }
            Picker("Time in zone", selection: $zoneTwoFocus) {
                Text("All zones").tag(false)
                Text("Zone 2").tag(true)
            }.pickerStyle(.segmented)
            if zoneTwoFocus {
                let color = Zones.all[1].color
                let total = vm.timeInZone[2]
                let scale = max(1, vm.timeInZone.reduce(0, +))
                HStack {
                    Text("Zone 2 · Aerobic").foregroundColor(color)
                    Spacer()
                    Text(vm.zones.label(2) + " bpm").foregroundColor(ZA.muted)
                }.font(.subheadline.bold())
                ZoneDurationBar(label: "Active", seconds: activeZone == 2 ? vm.liveRun.zoneTwoSeconds : 0,
                                scale: scale, color: color, active: activeZone == 2)
                ZoneDurationBar(label: "Total", seconds: total, scale: scale, color: color, active: false)
                Text("Active is your current stretch. Total excludes signal gaps and pauses.")
                    .font(.footnote).foregroundColor(ZA.muted)
            } else {
                TimeInZoneView(timeInZone: vm.timeInZone, currentZone: activeZone, zones: vm.zones)
            }
            if vm.usingManualBand || vm.usingAdaptiveBand || vm.useHRR {
                Text("\(vm.zoneMethod) · Alerts and bars use the same boundaries.")
                    .font(.caption).foregroundColor(ZA.muted)
            }
            if !strap.connected {
                Text("Connect a strap to track time in each zone.")
                    .font(.footnote).foregroundColor(ZA.muted)
            }
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(ZA.panel, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var charts: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Live zones", systemImage: "waveform.path.ecg").font(.headline)
            if vm.hrHistory.isEmpty {
                Text("The heart-rate timeline starts with your first cardio reading.")
                    .font(.subheadline).foregroundColor(ZA.muted)
            } else {
                ZoneGraphView(history: vm.hrHistory, zones: vm.zones, bpm: activeZone >= 0 ? liveBPM : nil)
                    .frame(height: 225)
            }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(ZA.panel, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var advanced: some View {
        VStack(alignment: .leading, spacing: 12) {
            DisclosureGroup("Calorie details") {
                EnergyCompareCard(vm: vm).padding(.top, 10)
            }
            Divider()
            DisclosureGroup("Adaptive heart rate") {
                VStack(alignment: .leading, spacing: 8) {
                    Toggle("Adaptive HRV zones", isOn: $adaptiveHRV).font(.subheadline.bold())
                    Text(adaptiveDescription).font(.footnote).foregroundColor(ZA.muted)
                }.padding(.top, 8)
            }
        }
        .padding(16).background(ZA.panel, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var adaptiveDescription: String {
        if vm.usingManualBand { return "Your manual alert range takes priority. Change it in Settings." }
        if !adaptiveHRV { return "Estimate a daily Zone 2 range from heart-rate variability with a compatible strap." }
        if vm.usingAdaptiveBand {
            return "Today’s estimated Zone 2 range is \(vm.floorBpm)–\(vm.ceilingBpm) bpm."
        }
        return "Experimental estimate. Needs at least two minutes of clean beat intervals and a sustained change. Your usual range applies until then."
    }

    private var controls: some View {
        VStack(spacing: 8) {
            if testing && !vm.active {
                Text("Finish the current test before starting cardio.")
                    .font(.footnote.bold()).foregroundColor(ZA.orange)
            } else if low || high {
                Text(high ? "Above target · Ease up" : "Below your target range")
                    .font(.footnote.bold()).foregroundColor(targetTint)
            }
            HStack(spacing: 12) {
                if vm.duration > 0 {
                    Button { showReset = true } label: {
                        Image(systemName: "arrow.counterclockwise").frame(width: 44, height: 48)
                    }
                    .foregroundColor(ZA.muted).accessibilityLabel("Reset without saving")
                    .confirmationDialog("Discard this cardio session?", isPresented: $showReset, titleVisibility: .visible) {
                        Button("Discard session", role: .destructive) { vm.reset() }
                    }
                }
                Button {
                    if vm.active { vm.pause() }
                    else if !testing { vm.start() }
                } label: {
                    Label(vm.active ? "Pause" : (vm.duration > 0 ? "Resume" : "Start cardio"),
                          systemImage: vm.active ? "pause.fill" : "play.fill")
                }
                .buttonStyle(StudioCTA())
                .disabled(testing && !vm.active)
                if vm.duration > 0 {
                    Button(action: finish) {
                        Text("Finish").frame(maxWidth: .infinity, minHeight: 54)
                            .foregroundColor(.white)
                            .background(ZA.raised, in: RoundedRectangle(cornerRadius: 17, style: .continuous))
                    }
                }
            }.font(.headline).buttonStyle(.plain)
        }
        .padding(.horizontal, 18).padding(.vertical, 10)
        .background(ZA.ink)
    }

    private func finish() {
        guard vm.duration > 0 else { return }
        let record = vm.makeRecord()
        store.add(record)
        // Only one Health export route per workout.
        if healthEnabled { vm.health.save(record) }
        else if healthShortcutEnabled { HealthShortcut.send(record) }
        onFinish(vm.duration)
        vm.reset()
        withAnimation { savedFlash = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            withAnimation { savedFlash = false }
        }
        if store.records.count >= 2 && !reviewAsked {
            reviewAsked = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { requestReview() }
        }
    }
}
