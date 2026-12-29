import SwiftUI

/// The plan and the log share a surface. The small steppers update the prescription
/// while the rows below them hold actual sets.
struct LiftTargets: View {
    let date: Date
    let move: GymMove
    @EnvironmentObject private var studio: Studio
    private var day: GymDay { studio.book.day(date) }
    @FocusState private var typing: Bool
    @State private var input = ""
    private var mass: String { GymDraft.format(day.prescription(move)?.pounds) }
    private var unit: String { move.unit == "sec" ? "Seconds" : (move.id == "bug" ? "Per side" : "Reps") }

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                adjuster("Sets", text: "\(day.total(move))", minus: day.total(move) > max(1, day.protectedCount(move)),
                         plus: day.total(move) < 20) { delta in
                    update { $0.sets += delta }
                }
                adjuster(unit, text: day.target(move).components(separatedBy: " ").first ?? "",
                         minus: day.goal(move) > 1, plus: day.goal(move) < 99) { delta in
                    let count = day.goal(move) + delta
                    update { $0.reps = count }
                }
            }
            if !move.isHomeGlute {
                HStack {
                    Text("Target weight").foregroundColor(ZA.muted)
                    Spacer()
                    TextField("Optional", text: Binding(
                        get: { typing ? input : mass },
                        set: { text in
                            input = text
                            let draft = GymDraft(load: text)
                            if draft.validLoad { update { $0.pounds = draft.pounds } }
                        }
                    )).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                        .focused($typing).onChange(of: typing) { editing in if editing { input = mass } }
                        .frame(width: 76, height: 35).padding(.horizontal, 8)
                        .background(ZA.ink.opacity(0.7), in: RoundedRectangle(cornerRadius: 9))
                        .accessibilityLabel("Target pounds for \(move.name)")
                    Text("lb")
                    if typing { Button("Done") { typing = false }.disabled(!GymDraft(load: input).validLoad) }
                }.font(.subheadline)
                if typing && !GymDraft(load: input).validLoad {
                    Text("Enter a positive weight below 10,000 lb or leave blank.").font(.caption).foregroundColor(ZA.orange)
                }
            }
        }
    }

    private func adjuster(_ label: String, text: String, minus: Bool, plus: Bool, change: @escaping (Int) -> Void) -> some View {
        HStack(spacing: 1) {
            Button { change(-1) } label: { Image(systemName: "minus").frame(width: 35, height: 44) }
                .disabled(!minus).accessibilityLabel("Fewer \(label)")
            VStack(spacing: 1) {
                Text(label).font(.caption).foregroundColor(ZA.muted)
                Text(text).font(.subheadline.bold().monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
            }.frame(maxWidth: .infinity)
            Button { change(1) } label: { Image(systemName: "plus").frame(width: 35, height: 44) }
                .disabled(!plus).accessibilityLabel("More \(label)")
        }.buttonStyle(.plain).font(.subheadline.bold())
            .background(ZA.raised, in: RoundedRectangle(cornerRadius: 12))
    }

    private func update(_ change: (inout LiftTarget) -> Void) {
        studio.update(date) { current in
            var plan = current.plan
            guard let index = plan.exercises.firstIndex(where: { $0.id == move.id }) else { return }
            change(&plan.exercises[index])
            _ = current.apply(plan)
        }
    }
}

struct ExerciseCard: View {
    let day: GymDay
    let move: GymMove
    @Binding var playing: WorkoutClip?
    @EnvironmentObject private var studio: Studio
    private var locked: Bool { day.protectedCount(move) > 0 }
    private var previous: GymSet? { studio.book.latest(move, before: day.date) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 4) {
                Text(move.name).font(.headline)
                Spacer()
                if !move.isCustom {
                    NavigationLink {
                        MoveGuide(move: move, day: day)
                    } label: {
                        Image(systemName: "info.circle").frame(width: 32, height: 38)
                    }.accessibilityLabel("View form for \(move.name)")
                }
                Button { shift(-1) } label: { Image(systemName: "arrow.up").frame(width: 32, height: 38) }
                    .disabled(day.moves.first?.id == move.id).accessibilityLabel("Move \(move.name) up")
                Button { shift(1) } label: { Image(systemName: "arrow.down").frame(width: 32, height: 38) }
                    .disabled(day.moves.last?.id == move.id).accessibilityLabel("Move \(move.name) down")
                if !locked {
                    Button { remove() } label: { Image(systemName: "minus.circle").frame(width: 32, height: 38) }
                        .foregroundColor(ZA.orange).accessibilityLabel("Remove \(move.name)")
                }
            }.buttonStyle(.plain)
            if let cue = move.intervalCue {
                VStack(alignment: .leading, spacing: 3) {
                    Text(cue).font(.subheadline).foregroundColor(ZA.muted)
                    HomeGlutesVideo(playing: $playing, move: move, slot: day.firstOpen(move) ?? 0)
                }
            }
            LiftTargets(date: day.date, move: move)
            if !Calendar.current.isDateInTomorrowOrLater(day.date) {
                Divider()
                LiveSetList(date: day.date, move: move)
            }
            if let previous {
                Text("Last time · " + previous.description(for: move)).font(.footnote).foregroundColor(ZA.muted)
            }
        }.studioTile()
    }

    private func shift(_ delta: Int) {
        studio.update(day.date) { current in
            var plan = current.plan
            guard let i = plan.exercises.firstIndex(where: { $0.id == move.id }),
                  plan.exercises.indices.contains(i + delta) else { return }
            plan.exercises.swapAt(i, i + delta)
            _ = current.apply(plan)
        }
    }

    private func remove() {
        studio.update(day.date) { current in
            var plan = current.plan
            plan.exercises.removeAll { $0.id == move.id }
            _ = current.apply(plan)
        }
    }
}

struct ExerciseAdder: View {
    let date: Date
    @EnvironmentObject private var studio: Studio
    @State private var name = ""
    @FocusState private var entering: Bool
    private var day: GymDay { studio.book.day(date) }
    private var clean: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var duplicate: Bool { day.moves.contains { $0.name.localizedCaseInsensitiveCompare(clean) == .orderedSame } }

    var body: some View {
        VStack(spacing: 10) {
            Menu {
                ForEach(GymMove.library) { move in
                    Button(move.name) {
                        add(LiftTarget(id: move.id, sets: move.sets(week: day.week, light: day.focus == .light)))
                    }.disabled(day.moves.contains { $0.id == move.id })
                }
            } label: {
                Label("Add exercise", systemImage: "plus.circle.fill").font(.headline).frame(maxWidth: .infinity, minHeight: 44)
            }
            HStack {
                TextField("Custom exercise name", text: $name).focused($entering).submitLabel(.done)
                    .padding(12).background(ZA.ink, in: RoundedRectangle(cornerRadius: 12))
                Button("Add") {
                    add(LiftTarget(id: "custom." + UUID().uuidString, name: clean))
                    name = ""
                    entering = false
                }.disabled(clean.isEmpty || duplicate || clean.count > 60).frame(minWidth: 44, minHeight: 44)
            }
            if duplicate || clean.count > 60 {
                Text("Use a unique name of up to 60 characters.").font(.footnote).foregroundColor(ZA.orange)
            }
        }.studioTile()
    }

    private func add(_ item: LiftTarget) {
        studio.update(date) { current in
            var plan = current.plan
            if plan.exercises.isEmpty && plan.title == GymFocus.rest.rawValue { plan.title = "Strength" }
            plan.exercises.append(item)
            _ = current.apply(plan)
        }
    }
}

struct RepeatWorkout: View {
    let date: Date
    @EnvironmentObject private var studio: Studio
    private var day: GymDay { studio.book.day(date) }
    private var template: GymPlan? { studio.book.recurringPlan(date) }
    private var weekday: String { date.formatted(.dateTime.weekday(.wide)) }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                if day.plan != template {
                    Button(template == nil ? "Repeat every \(weekday)" : "Update every \(weekday)") {
                        _ = studio.setPlan(day.plan, date: date, repeatWeekly: true, stopRepeating: false)
                    }.frame(minHeight: 44)
                } else {
                    Label("Every \(weekday)", systemImage: "repeat").foregroundColor(ZA.muted)
                }
                Spacer()
                if template != nil {
                    Button("Stop repeating") {
                        _ = studio.setPlan(day.plan, date: date, repeatWeekly: false, stopRepeating: true)
                    }.frame(minHeight: 44).foregroundColor(ZA.orange)
                }
            }.font(.subheadline.bold())
            Text("Edits save on this date. Repeat copies the targets to future weeks and keeps existing logs.")
                .font(.footnote).foregroundColor(ZA.muted)
        }
    }
}

private extension Calendar {
    func isDateInTomorrowOrLater(_ date: Date) -> Bool { startOfDay(for: date) > startOfDay(for: Date()) }
}
