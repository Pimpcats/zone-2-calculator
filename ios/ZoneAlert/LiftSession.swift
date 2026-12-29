import SwiftUI
import UIKit

struct MoveGuide: View {
    let move: GymMove
    let day: GymDay
    @EnvironmentObject private var studio: Studio

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 17) {
                Text(move.name).font(.system(.largeTitle, design: .rounded).bold())
                Text("\(day.total(move)) × \(move.target)").font(.title3.bold()).foregroundColor(day.focus.tint)
                MoveForm(move: move)
                ForEach(Array(day.sets.filter { $0.move == move.id }.enumerated()), id: \.offset) { n, entry in
                    LabeledContent("Set \(n + 1)", value: entry.description(for: move))
                }
                if let logged = studio.book.latest(move, before: day.date) {
                    Text("Last time · " + logged.description(for: move)).foregroundColor(ZA.muted)
                }
                Text("Rest for 1–2 minutes between sets. Finish with two good reps left. After two sessions at the top of the range with good form, try the smallest weight increase.")
                Text("Stop if you feel sharp pain, joint pain or back pain.").foregroundColor(ZA.orange)
            }.frame(maxWidth: .infinity, alignment: .leading).padding(19)
        }
        .background(ZA.ink.ignoresSafeArea())
        .toolbar(.visible, for: .navigationBar)
        .navigationTitle("Exercise guide").navigationBarTitleDisplayMode(.inline)
    }
}

private struct MoveForm: View {
    let move: GymMove
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ExerciseDiagram(id: move.id)
            Text(move.instruction)
            VStack(alignment: .leading, spacing: 6) {
                Label("What to feel", systemImage: "scope").font(.subheadline.bold()).foregroundColor(ZA.lime)
                Text(move.sensation).font(.subheadline)
            }.frame(maxWidth: .infinity, alignment: .leading).studioTile(ZA.lime.opacity(0.065))
        }
    }
}

struct LiftSession: View {
    let date: Date
    @EnvironmentObject private var studio: Studio
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @AppStorage("za.restSeconds") private var restSeconds = 90
    @AppStorage("za.cardioGoal") private var overrideMinutes = 0
    @State private var choice: String?
    @State private var restUntil: Date?
    @State private var warmUntil: Date?
    @State private var startHold: Date?
    @State private var clock = Date()
    @State private var reps = 1
    @State private var load = ""
    @State private var priorIdle = false
    @FocusState private var editing: Bool

    private var day: GymDay { studio.book.day(date) }
    private var current: GymMove? { day.pending.first(where: { $0.id == choice }) ?? day.pending.first }
    private var rest: Int { seconds(to: restUntil) }
    private var weight: Double? {
        guard let n = Double(load.replacingOccurrences(of: ",", with: ".")), n.isFinite, n > 0, n < 10000 else { return nil }
        return n
    }
    private func seconds(to deadline: Date?) -> Int {
        guard let deadline else { return 0 }
        return max(0, Int(ceil(deadline.timeIntervalSince(clock))))
    }
    private func time(_ seconds: Int) -> String { String(format: "%02d:%02d", seconds / 60, seconds % 60) }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button("Close") { dismiss() }.frame(minHeight: 44)
                Spacer()
                Text(day.focus.rawValue).font(.headline)
                Spacer()
                Button("Undo") { undo() }.disabled(day.sets.isEmpty).frame(minHeight: 44)
            }.padding(.horizontal, 19)
            ProgressView(value: Double(day.sets.count), total: Double(max(1, day.planned)))
                .tint(day.focus.tint).padding(.horizontal, 19)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if day.finished { complete }
                    else if !day.warm { warmUp }
                    else if let move = current { workout(move) }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(19)
            }
            .id("\(day.warm)-\(day.sets.count)-\(current?.id ?? "")")
            .scrollDismissesKeyboard(.interactively)
            footer
        }
        .background(ZA.ink.ignoresSafeArea()).tint(ZA.lime)
        .interactiveDismissDisabled()
        .onAppear {
            priorIdle = UIApplication.shared.isIdleTimerDisabled
            UIApplication.shared.isIdleTimerDisabled = true
            prepare()
        }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = priorIdle }
        .onChange(of: phase) { scene in
            if scene != .active { startHold = nil }
            else { tick() }
        }
        .onReceive(Timer.publish(every: 0.4, on: .main, in: .common).autoconnect()) { _ in
            if restUntil != nil || warmUntil != nil || startHold != nil { tick() }
        }
    }

    private var warmUp: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Before your first set").studioCaption()
            Text("Warm up").font(.system(.largeTitle, design: .rounded).bold())
            Text("Walk easily for five minutes. Relax your shoulders and let your breathing settle.")
            VStack(spacing: 12) {
                Image(systemName: "figure.walk").font(.system(size: 42)).foregroundColor(ZA.lime)
                Text(time(warmUntil == nil ? 300 : seconds(to: warmUntil)))
                    .font(.system(size: 62, weight: .bold, design: .rounded)).monospacedDigit()
            }.frame(maxWidth: .infinity).padding(.vertical, 18).studioTile()
            Text("Use light weights at first. Stop each set with about two good reps left. Stop exercising if you feel sharp pain, joint pain or back pain.")
                .foregroundColor(ZA.muted)
        }
    }

    @ViewBuilder private func workout(_ move: GymMove) -> some View {
        HStack {
            Text("Set \(day.count(move) + 1) of \(day.total(move))").studioCaption(day.focus.tint)
            Spacer()
            if day.pending.count > 1 {
                Menu {
                    ForEach(day.pending) { option in
                        Button(option.name) { choice = option.id; prepare() }
                    }
                } label: { Label("Switch", systemImage: "arrow.left.arrow.right").font(.subheadline.bold()) }
                .accessibilityLabel("Choose another exercise")
            }
        }
        Text(move.name).font(.system(.title, design: .rounded).bold())
        Text(move.target).font(.title3.bold()).foregroundColor(day.focus.tint)
        MoveForm(move: move)
        if let previous = studio.book.latest(move, before: date) {
            Text("Last time · " + previous.description(for: move)).font(.subheadline).foregroundColor(ZA.muted)
        }
        if day.focus == .light {
            Text("Light day · Reduce the weight and keep this easy.").font(.subheadline.bold()).foregroundColor(ZA.orange)
        }
    }

    private var complete: some View {
        VStack(alignment: .leading, spacing: 16) {
            Image(systemName: "checkmark.circle.fill").font(.system(size: 54)).foregroundColor(ZA.lime)
            Text("Strength complete").font(.system(.largeTitle, design: .rounded).bold())
            Text("\(day.sets.count) sets logged").font(.title3).foregroundColor(ZA.muted)
            ForEach(day.focus.moves) { move in
                VStack(alignment: .leading, spacing: 5) {
                    Text(move.name).font(.headline)
                    Text(day.sets.filter { $0.move == move.id }.map { $0.description(for: move) }.joined(separator: "   /   "))
                        .foregroundColor(ZA.muted).font(.subheadline)
                }
            }
            if day.focus.hasCardio {
                Text("Next up · \(day.minutes(override: overrideMinutes)) minutes of conversational cardio, then five easy minutes. Shorten it if needed.")
            } else {
                Text("That’s everything for today. Cool down at an easy pace.")
            }
        }
    }

    private var footer: some View {
        VStack(spacing: 8) {
            if day.finished {
                if day.focus.hasCardio {
                    Button("Set up cardio") {
                        studio.openCardioAfterStrength = true
                        dismiss()
                    }.buttonStyle(StudioCTA())
                }
                Button("Done for today") { dismiss() }.frame(minHeight: 44)
            } else if !day.warm {
                if warmUntil == nil {
                    Button("Start 5 minutes") { clock = Date(); warmUntil = clock.addingTimeInterval(300) }.buttonStyle(StudioCTA())
                }
                Button(warmUntil == nil ? "Already warmed up" : "Finish warm-up") { finishWarmUp() }
                    .frame(minHeight: 44)
            } else if rest > 0 {
                HStack {
                    Label("Rest", systemImage: "timer").font(.headline).foregroundColor(ZA.lilac)
                    Text(time(rest)).font(.title.bold()).monospacedDigit()
                    Spacer()
                    Button("+30s") { restUntil = restUntil?.addingTimeInterval(30) }.frame(minWidth: 48, minHeight: 44)
                    Button("Skip") { restUntil = nil }.frame(minWidth: 48, minHeight: 44)
                }.studioTile()
            } else if let move = current {
                inputs(move)
                Button {
                    editing = false
                    studio.update(date) { $0.append(GymSet(move: move.id, reps: reps, pounds: move.usesLoad ? weight : nil)) }
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    if !day.finished { clock = Date(); restUntil = clock.addingTimeInterval(Double(restSeconds)) }
                    prepare()
                } label: {
                    Label(day.sets.count + 1 == day.planned ? "Log final set" : "Log set", systemImage: "checkmark")
                }.buttonStyle(StudioCTA())
                    .disabled((move.usesLoad && !load.isEmpty && weight == nil) || startHold != nil)
            }
        }
        .padding(.horizontal, 19).padding(.vertical, 10)
        .background(ZA.ink)
    }

    @ViewBuilder private func inputs(_ move: GymMove) -> some View {
        if move.id == "plank" {
            Button {
                if let startHold {
                    reps = max(1, min(reps, Int(Date().timeIntervalSince(startHold))))
                    self.startHold = nil
                } else { clock = Date(); startHold = clock }
            } label: {
                if let startHold {
                    Label("End hold · \(seconds(to: startHold.addingTimeInterval(Double(reps))))s", systemImage: "stop.fill")
                } else { Label("Start hold timer", systemImage: "timer") }
            }.frame(minHeight: 44)
        }
        HStack {
            if move.usesLoad {
                HStack {
                    TextField("Weight", text: $load).keyboardType(.decimalPad).focused($editing)
                        .frame(maxWidth: 90).textFieldStyle(.plain).accessibilityLabel("Optional weight in pounds")
                    Text("lb").font(.caption).foregroundColor(ZA.muted)
                }.padding(12).background(ZA.panel, in: RoundedRectangle(cornerRadius: 12))
            }
            Spacer(minLength: 4)
            if editing {
                Button("Done") { editing = false }.frame(minHeight: 44)
            } else {
                Stepper("\(reps) \(move.unit)", value: $reps, in: 1...99).fixedSize().disabled(startHold != nil)
            }
        }
        if move.usesLoad && !load.isEmpty && weight == nil {
            Text("Enter a positive weight or leave it blank.").font(.caption).foregroundColor(ZA.orange)
        }
    }

    private func prepare() {
        editing = false
        startHold = nil
        guard let move = current else { return }
        let prior = day.sets.last { $0.move == move.id }
        let previous = prior ?? studio.book.latest(move, before: date)
        reps = min(move.reps.upperBound, max(move.reps.lowerBound, previous?.reps ?? move.reps.lowerBound))
        let loadToShow = day.focus == .light ? prior?.pounds : previous?.pounds
        load = loadToShow.map { $0.formatted(.number.grouping(.never)) } ?? ""
    }
    private func undo() {
        choice = day.sets.last?.move
        restUntil = nil
        studio.update(date) { if !$0.sets.isEmpty { $0.sets.removeLast() } }
        prepare()
    }
    private func finishWarmUp() {
        warmUntil = nil
        studio.update(date) { $0.warm = true }
        prepare()
    }
    private func tick() {
        clock = Date()
        if warmUntil != nil && seconds(to: warmUntil) == 0 { finishWarmUp(); signal() }
        if restUntil != nil && rest == 0 { restUntil = nil; signal() }
        if let startHold, clock.timeIntervalSince(startHold) >= Double(reps) { self.startHold = nil; signal() }
    }
    private func signal() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
}
