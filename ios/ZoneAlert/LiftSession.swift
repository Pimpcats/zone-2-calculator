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
                Text("\(day.total(move)) × \(day.target(move))").font(.title3.bold()).foregroundColor(day.focus.tint)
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
            if move.isCustom {
                Label("Custom exercise", systemImage: "dumbbell.fill")
                    .font(.headline).foregroundColor(ZA.lilac)
            } else {
                ExerciseDiagram(id: move.id)
                Text(move.instruction)
                VStack(alignment: .leading, spacing: 6) {
                    Label("What to feel", systemImage: "scope").font(.subheadline.bold()).foregroundColor(ZA.lime)
                    Text(move.sensation).font(.subheadline)
                }.frame(maxWidth: .infinity, alignment: .leading).studioTile(ZA.lime.opacity(0.065))
            }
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
    @State private var showLedger = false
    @State private var priorIdle = false

    private var day: GymDay { studio.book.day(date) }
    private var current: GymMove? { day.pending.first(where: { $0.id == choice }) ?? day.pending.first }
    private var rest: Int { seconds(to: restUntil) }
    private func counter(_ move: GymMove) -> Binding<GymDraft> {
        Binding(get: {
            day.draft(move, previous: studio.book.latest(move, before: date))
        }, set: { value in
            studio.update(date) { $0.editDraft(value, for: move) }
        })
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
                Text(day.title).font(.headline).lineLimit(1)
                Spacer()
                Button("Set log") {
                    startHold = nil
                    showLedger = true
                }.frame(minHeight: 44)
            }.padding(.horizontal, 19)
            ProgressView(value: Double(day.sets.count), total: Double(max(1, day.planned)))
                .tint(day.focus.tint).padding(.horizontal, 19)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if day.planned == 0 {
                        Text("No strength exercises planned.").font(.title2.bold())
                        Button("Back to Today") { dismiss() }.buttonStyle(StudioCTA())
                    } else if day.finished { complete }
                    else if !day.warm { warmUp }
                    else if let move = current { workout(move) }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(19)
            }
            .id("\(day.warm)-\(day.sets.count)-\(current?.id ?? "")")
            .scrollDismissesKeyboard(.interactively)
            if day.planned > 0 { footer }
        }
        .background(ZA.ink.ignoresSafeArea()).tint(ZA.lime)
        .interactiveDismissDisabled()
        .sheet(isPresented: $showLedger, onDismiss: {
            if day.warm { warmUntil = nil }
            if day.finished { restUntil = nil }
            if !day.pending.contains(where: { $0.id == choice }) { choice = nil }
        }) { SetLedger(date: date) }
        .onAppear {
            priorIdle = UIApplication.shared.isIdleTimerDisabled
            UIApplication.shared.isIdleTimerDisabled = true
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
                        Button(option.name) { choice = option.id; startHold = nil }
                    }
                } label: { Label("Switch", systemImage: "arrow.left.arrow.right").font(.subheadline.bold()) }
                .accessibilityLabel("Choose another exercise")
            }
        }
        Text(move.name).font(.system(.title, design: .rounded).bold())
        Text(day.target(move) + (day.prescription(move)?.pounds.map { " · Target \($0.formatted()) lb" } ?? ""))
            .font(.title3.bold()).foregroundColor(day.focus.tint)
        if day.count(move) > 0 {
            ForEach(Array(day.sets.filter { $0.move == move.id }.enumerated()), id: \.offset) { n, saved in
                Label("Set \(n + 1) · " + saved.description(for: move), systemImage: "checkmark.circle.fill")
                    .font(.subheadline.weight(.semibold)).foregroundColor(ZA.lime)
            }
        }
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
            ForEach(day.moves) { move in
                VStack(alignment: .leading, spacing: 5) {
                    Text(move.name).font(.headline)
                    Text(day.sets.filter { $0.move == move.id }.map { $0.description(for: move) }.joined(separator: "   /   "))
                        .foregroundColor(ZA.muted).font(.subheadline)
                }
            }
            if day.minutes(override: overrideMinutes) > 0 {
                Text("Next up · \(day.minutes(override: overrideMinutes)) minutes of conversational cardio, then five easy minutes. Shorten it if needed.")
            } else {
                Text("That’s everything for today. Cool down at an easy pace.")
            }
        }
    }

    private var footer: some View {
        VStack(spacing: 8) {
            if day.finished {
                if day.minutes(override: overrideMinutes) > 0 {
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
                HStack(spacing: 5) {
                    Label("Rest", systemImage: "timer").font(.headline).foregroundColor(ZA.lilac)
                    Text(time(rest)).font(.title.bold()).monospacedDigit()
                    Spacer()
                    Button("+30s") { restUntil = restUntil?.addingTimeInterval(30) }.frame(minWidth: 48, minHeight: 44)
                    Button("Undo") { undo() }.frame(minWidth: 44, minHeight: 44)
                    Button("Skip") { restUntil = nil }.frame(minWidth: 48, minHeight: 44)
                }.studioTile()
            } else if let move = current {
                inputs(move)
                Button {
                    guard let entry = counter(move).wrappedValue.entry(for: move) else { return }
                    studio.update(date) { $0.append(entry) }
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    if !day.finished { clock = Date(); restUntil = clock.addingTimeInterval(Double(restSeconds)) }
                } label: {
                    Label(day.sets.count + 1 == day.planned ? "Log final set" : "Log set", systemImage: "checkmark")
                }.buttonStyle(StudioCTA())
                    .disabled(counter(move).wrappedValue.entry(for: move) == nil || startHold != nil)
            }
        }
        .padding(.horizontal, 19).padding(.vertical, 10)
        .background(ZA.ink)
    }

    @ViewBuilder private func inputs(_ move: GymMove) -> some View {
        if move.id == "plank" {
            Button {
                if let startHold {
                    let held = min(day.goal(move), Int(Date().timeIntervalSince(startHold)))
                    counter(move).wrappedValue.mark(held)
                    self.startHold = nil
                } else { clock = Date(); startHold = clock }
            } label: {
                if let startHold {
                    Label("End hold · \(seconds(to: startHold.addingTimeInterval(Double(day.goal(move)))))s", systemImage: "stop.fill")
                } else { Label("Start \(day.goal(move))s hold", systemImage: "timer") }
            }.frame(minHeight: 44)
        }
        RepCounter(move: move, goal: day.goal(move), draft: counter(move))
            .id("\(move.id)-\(day.count(move))").disabled(startHold != nil)
    }

    private func undo() {
        choice = day.sets.last?.move
        restUntil = nil
        studio.update(date) { if !$0.sets.isEmpty { $0.sets.removeLast() } }
    }
    private func finishWarmUp() {
        warmUntil = nil
        studio.update(date) { $0.warm = true }
    }
    private func tick() {
        clock = Date()
        if warmUntil != nil && seconds(to: warmUntil) == 0 { finishWarmUp(); signal() }
        if restUntil != nil && rest == 0 { restUntil = nil; signal() }
        if let startHold, let move = current, move.id == "plank",
           clock.timeIntervalSince(startHold) >= Double(day.goal(move)) {
            counter(move).wrappedValue.mark(day.goal(move))
            self.startHold = nil
            signal()
        }
    }
    private func signal() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
}
