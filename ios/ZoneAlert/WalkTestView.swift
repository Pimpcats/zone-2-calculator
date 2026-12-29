import SwiftUI
import Combine
import UIKit

private extension WalkStage {
    var speed: String { String(format: "%.1f", mph) }
    var setting: String { "\(speed) mph · \(grade)% incline" }
}

private extension WalkSpeech {
    var label: String {
        switch self {
        case .easy: return "Could sing"
        case .comfortable: return "Could talk"
        case .difficult: return "A few words"
        }
    }
}

struct WalkTestView: View {
    @ObservedObject var vm: WorkoutViewModel
    @ObservedObject var hrm: HeartRateManager
    @AppStorage("walkTest.history.v1") private var stored = Data()
    @State private var showingWalk = false
    @State private var confirmClear = false

    private var busy: Bool {
        vm.active || vm.restingTesting || vm.recoveryTesting || vm.ownzoneTesting || vm.intervalActive
    }
    private var history: WalkHistory {
        (try? JSONDecoder().decode(WalkHistory.self, from: stored)) ?? WalkHistory()
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Label("30 minutes · 6 steps", systemImage: "figure.walk")
                        .font(.title3.bold())
                    Text("Find a treadmill pace where you can speak a full sentence while breathing a little faster.")
                    Label("Set the speed and incline shown.", systemImage: "1.circle.fill")
                    Label("Walk for 5 minutes.", systemImage: "2.circle.fill")
                    Label("Say a sentence and rate the effort.", systemImage: "3.circle.fill")
                }
                .listRowBackground(ZA.panel)
                Section {
                    if busy {
                        Text("Finish your workout or other test first.")
                    } else if hrm.demoMode {
                        Text("Turn off Demo mode in Settings first.")
                    } else {
                        Button { showingWalk = true } label: {
                            Label("Begin walk", systemImage: "play.fill")
                                .font(.headline).frame(maxWidth: .infinity, minHeight: 38)
                        }
                        .buttonStyle(StudioCTA())
                        if hrm.connected {
                            Label(hrm.deviceName ?? "Strap connected", systemImage: "heart.fill")
                        } else {
                            Button { vm.connect() } label: {
                                Label("Connect strap (optional)", systemImage: "heart")
                            }
                            if hrm.statusText != "Idle" { Text(hrm.statusText).font(.footnote) }
                        }
                    }
                } footer: {
                    Text("Keep this screen open. You control the treadmill. Stop if you feel pain, dizziness or unusual shortness of breath.")
                }

                let saved = history
                Section {
                    if let match = saved.sharedSetting {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Comfortable on all 3 days").font(.subheadline)
                            Text(WalkTest.stages[match].setting).font(.headline).foregroundColor(ZA.lime)
                            let rates = saved.days.compactMap { day in
                                day.results.first(where: { $0.index == match })?.bpm
                            }
                            if rates.count == 3 {
                                Text("Last-minute averages · " + rates.map { String($0) }.joined(separator: " / ") + " bpm")
                                    .font(.subheadline)
                            }
                        }
                    } else {
                        Text(saved.days.count == 3
                             ? "No single setting felt comfortable on all 3 days. Keep the pace easy and use the talk check."
                             : "Try the walk on 3 different days to find a setting that feels comfortable each time.")
                    }
                    ForEach(saved.days, id: \.date) { day in
                        NavigationLink {
                            ScrollView { WalkReport(day: day).padding() }
                                .navigationTitle("Walk details")
                        } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(day.date, style: .date).font(.headline)
                                if let point = day.firstMatch {
                                    Text(WalkTest.stages[point.index].setting + (point.bpm.map { " · \($0) bpm" } ?? ""))
                                } else {
                                    Text("No matching step")
                                }
                            }
                        }
                    }
                    if !saved.days.isEmpty {
                        Button("Clear walk history", role: .destructive) { confirmClear = true }
                            .confirmationDialog("Delete these walk results?", isPresented: $confirmClear) {
                                Button("Delete results", role: .destructive) { stored = Data() }
                            }
                    }
                } header: {
                    Text("Walk history · \(saved.days.count) of 3 days")
                } footer: {
                    Text("Keeps the latest walk per day on this device. This estimates a conversational pace. It can’t measure FatMax or change your heart-rate zones.")
                }
            }
            .scrollContentBackground(.hidden)
            .background(ZA.ink)
            .navigationTitle("Walk Test")
        }
        .fullScreenCover(isPresented: $showingWalk) {
            GuidedWalk(hrm: hrm) { day in
                var updated = history
                updated.save(day)
                if let data = try? JSONEncoder().encode(updated) { stored = data }
            }
            .interactiveDismissDisabled()
        }
    }
}

private struct GuidedWalk: View {
    @ObservedObject var hrm: HeartRateManager
    let save: (WalkDay) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var walk = WalkTest()
    @State private var answer: WalkSpeech?
    @State private var report: WalkDay?
    @State private var confirmEnd = false
    @State private var originalIdleState = false
    @State private var currentBPM: Int?
    @State private var lastReading: TimeInterval = 0
    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }
    private var clock: String { String(format: "%02d:%02d", walk.remaining / 60, walk.remaining % 60) }

    var body: some View {
        VStack(spacing: 0) {
            if let report {
                ScrollView { WalkReport(day: report).padding() }
                primary("Done") { dismiss() }.padding()
            } else {
                header
                ScrollView {
                    VStack(spacing: 20) {
                        if walk.remaining == 0 {
                            checkIn
                        } else {
                            instructions
                        }
                    }
                    .padding(.horizontal, 20).padding(.vertical, 10)
                    .frame(maxWidth: .infinity)
                }
                .id(walk.remaining == 0 ? (answer == nil ? 1 : 2) : 0)
                controls
            }
        }
        .background(ZA.ink.ignoresSafeArea())
        .onAppear {
            originalIdleState = UIApplication.shared.isIdleTimerDisabled
            UIApplication.shared.isIdleTimerDisabled = true
            cue("Warm up. Set the treadmill to 2 miles per hour, zero incline.")
        }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = originalIdleState }
        .onChange(of: phase) { newPhase in
            if newPhase != .active { walk.pause(at: now) }
            UIApplication.shared.isIdleTimerDisabled = newPhase == .active && report == nil ? true : originalIdleState
        }
        .onChange(of: walk.index) { _ in
            cue("\(walk.stage.name). Set \(walk.stage.speed) miles per hour, \(walk.stage.grade) percent incline.")
        }
        .onChange(of: walk.remaining) { remaining in
            if remaining == 60 { cue("One minute left. Say the sentence on screen.") }
            if remaining == 0 {
                cue(walk.isCoolingDown ? "Stop the treadmill safely before answering." : "Step complete. How did that feel?")
            }
        }
        .onReceive(Timer.publish(every: 0.5, on: .main, in: .common).autoconnect()) { _ in
            if walk.running { walk.tick(at: now) }
            if currentBPM != nil && now - lastReading > 5 { currentBPM = nil }
        }
        .task {
            // Ignore the initial cached reading and accept each real BLE update, even
            // when two consecutive measurements have exactly the same value.
            for await value in hrm.$bpm.dropFirst().values {
                guard let value, value > 0, hrm.connected, !hrm.demoMode else {
                    currentBPM = nil
                    continue
                }
                lastReading = now
                currentBPM = value
                walk.record(bpm: value, at: lastReading)
            }
        }
        .confirmationDialog("End this walk without saving?", isPresented: $confirmEnd, titleVisibility: .visible) {
            Button("End walk", role: .destructive) { dismiss() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Stop the treadmill yourself. Ending the timer won’t stop the belt.")
        }
    }

    private var header: some View {
        VStack(spacing: 10) {
            HStack {
                Text("Step \(walk.index + 1) of \(WalkTest.stages.count)").font(.headline)
                Spacer()
                Button("End", role: .destructive) {
                    walk.pause(at: now)
                    confirmEnd = true
                }.frame(minHeight: 44)
            }
            HStack(spacing: 5) {
                ForEach(WalkTest.stages.indices, id: \.self) { i in
                    Capsule().fill(i == walk.index ? ZA.lime :
                        (walk.results.contains { $0.index == i } ? Color.white : Color.gray.opacity(0.4)))
                        .frame(height: 5)
                }
            }
        }.padding(.horizontal, 20).padding(.bottom, 8)
    }

    private var instructions: some View {
        VStack(spacing: 16) {
            Text(walk.stage.name).font(.largeTitle.bold())
            Text(walk.running ? "Keep walking at this setting" : "Set your treadmill")
                .foregroundColor(.secondary)
            HStack(spacing: 10) {
                metric(walk.stage.speed, "Speed · mph")
                metric("\(walk.stage.grade)%", "Incline")
            }
            Text(clock).font(.system(size: 72, weight: .bold, design: .rounded))
                .monospacedDigit().minimumScaleFactor(0.6).lineLimit(1)
                .accessibilityLabel("\(walk.remaining / 60) minutes, \(walk.remaining % 60) seconds left")
            if let bpm = currentBPM, hrm.connected {
                Label("\(bpm) bpm", systemImage: "heart.fill")
                    .foregroundColor(.red).font(.title2.bold()).monospacedDigit()
            } else if hrm.connected {
                Text("Waiting for heart rate…").foregroundColor(.secondary)
            } else {
                Button("Connect strap (optional)") { hrm.startScanning() }.tint(ZA.lime)
            }
            if !walk.running && walk.elapsed > 0 {
                Text("Timer paused. Check the treadmill before you resume.")
            } else if walk.remaining <= 60 {
                sentence
            } else if walk.isCoolingDown {
                Text("Slow down. Walk more slowly if needed.")
            } else {
                Text("In the last minute, you’ll say a sentence out loud.")
                    .foregroundColor(.secondary)
            }
        }
        .multilineTextAlignment(.center)
    }

    private func metric(_ value: String, _ label: String) -> some View {
        VStack(spacing: 4) {
            Text(value).font(.system(size: 42, weight: .bold, design: .rounded)).foregroundColor(ZA.lime)
            Text(label).font(.headline)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 14)
        .background(ZA.lime.opacity(0.11), in: RoundedRectangle(cornerRadius: 18))
    }

    private var sentence: some View {
        VStack(spacing: 8) {
            Text("Say this out loud").font(.headline).foregroundColor(ZA.lime)
            Text("“I can keep walking at this pace and still have a conversation.”").font(.title3)
        }
    }

    @ViewBuilder private var checkIn: some View {
        Text("\(walk.stage.name) complete").font(.headline).foregroundColor(ZA.lime)
        if walk.isCoolingDown {
            Text("Stop the treadmill safely before answering.").font(.headline)
        } else if answer == .difficult {
            Text("Slow down now. Cool down next.").font(.headline).foregroundColor(.orange)
        }
        if let speech = answer {
            Text("How hard was it?").font(.title.bold())
            Text("1 = very easy    ·    10 = maximum").foregroundColor(.secondary)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 5), spacing: 12) {
                ForEach(1...10, id: \.self) { effort in
                    Button { rate(speech, effort) } label: {
                        Text("\(effort)").font(.title3.bold()).frame(maxWidth: .infinity, minHeight: 48)
                    }
                    .buttonStyle(.bordered).tint(ZA.lime)
                    .accessibilityLabel("Effort \(effort) out of 10")
                }
            }
            Button("Change speech answer") { answer = nil }.tint(ZA.lime)
        } else {
            Text("How was your breathing?").font(.title.bold()).multilineTextAlignment(.center)
            Text("“I can keep walking at this pace and still have a conversation.”")
                .multilineTextAlignment(.center).foregroundColor(.secondary)
            option("Easy enough to sing", .easy)
            option("Breathing faster, full sentence", .comfortable)
            option("Only a few words at a time", .difficult)
        }
    }

    private func option(_ title: String, _ choice: WalkSpeech) -> some View {
        Button {
            answer = choice
            if choice == .difficult && !walk.isCoolingDown { cue("Slow down now.") }
        } label: {
            Text(title).font(.headline).frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.bordered).tint(ZA.lime)
    }

    private var controls: some View {
        VStack(spacing: 8) {
            if walk.running {
                primary("Pause timer") { walk.pause(at: now) }
            } else if walk.remaining > 0 {
                primary(walk.elapsed > 0 ? "Resume timer" : "Start 5 minutes") { walk.resume(at: now) }
            }
            if !walk.isCoolingDown {
                Button("Too hard? Cool down") {
                    answer = nil
                    walk.coolDown()
                }.frame(minHeight: 44).tint(.orange)
            }
        }.padding(.horizontal, 20).padding(.vertical, 10)
    }

    private func primary(_ text: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(text).font(.headline).foregroundColor(.black)
                .frame(maxWidth: .infinity, minHeight: 40)
        }.buttonStyle(.borderedProminent).tint(ZA.lime)
    }

    private func rate(_ speech: WalkSpeech, _ effort: Int) {
        walk.finishStage(speech: speech, effort: effort)
        answer = nil
        if walk.complete {
            let day = WalkDay(date: Date(), results: walk.results)
            save(day)
            report = day
            UIApplication.shared.isIdleTimerDisabled = originalIdleState
            cue("Walk complete.")
        }
    }

    private func cue(_ text: String) {
        guard phase == .active else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        if hrm.voiceEnabled { hrm.say(text) }
    }
}

private struct WalkReport: View {
    let day: WalkDay

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let point = day.firstMatch {
                Text("Your starting pace").font(.title.bold())
                Text(WalkTest.stages[point.index].setting).font(.title2.bold()).foregroundColor(ZA.lime)
                if let bpm = point.bpm { Text("Last-minute average · \(bpm) bpm") }
                Text("This was the first step where you could talk while breathing faster and rated the effort 3–4 out of 10.")
            } else {
                Text("Walk complete").font(.title.bold())
                Text("No step matched both a full sentence with faster breathing and an effort of 3–4 out of 10. Keep your next walk comfortable.")
            }
            if !day.results.contains(where: { (1...4).contains($0.index) }) {
                Text("Only walks with a completed middle step count toward your 3 days.")
                    .font(.subheadline).foregroundColor(.secondary)
            }
            ForEach(day.results, id: \.index) { point in
                let stage = WalkTest.stages[point.index]
                Divider()
                HStack {
                    Text(stage.name).bold()
                    Spacer()
                    Text(point.bpm.map { "\($0) bpm" } ?? "—").monospacedDigit()
                }
                Text(stage.setting)
                Text("\(point.speech.label) · Effort \(point.effort)/10")
                    .font(.subheadline).foregroundColor(.secondary)
            }
            Text("Each average uses the final minute. A dash means fewer than 30 seconds of heart-rate data.")
                .font(.footnote).foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
