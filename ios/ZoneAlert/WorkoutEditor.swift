import SwiftUI

/// Stage the entire workout until Save. Set history and unfinished reps stay in GymDay.
struct WorkoutEditor: View {
    let day: GymDay
    @EnvironmentObject private var studio: Studio
    @Environment(\.dismiss) private var dismiss
    @State private var plan: GymPlan
    @State private var expanded: String?
    @State private var weights: [String: String] = [:]
    @State private var scope = Scope.dateOnly
    @State private var preset: GymFocus?
    @State private var customName = ""
    @State private var adding = false
    @State private var conflict = false

    private enum Scope: Hashable { case dateOnly, weekly, stop }

    init(day: GymDay) {
        self.day = day
        _plan = State(initialValue: day.plan)
    }

    private var hasProgress: Bool { !day.sets.isEmpty || !(day.drafts ?? [:]).isEmpty }
    private var weekday: String { day.date.formatted(.dateTime.weekday(.wide)) }
    private var repeating: Bool { studio.book.repeats(on: day.date) }
    private var newName: String { customName.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var canAdd: Bool {
        !newName.isEmpty && !plan.exercises.contains { $0.move.name.localizedCaseInsensitiveCompare(newName) == .orderedSame }
    }

    var body: some View {
        NavigationStack {
            Form {
                details
                exercises
                cardio
                schedule
            }
            .scrollContentBackground(.hidden)
            .background(ZA.ink)
            .scrollDismissesKeyboard(.interactively)
            .tint(ZA.lime)
            .navigationTitle("Edit workout")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(badWeight)
                }
            }
            .interactiveDismissDisabled(plan != day.plan || scope != .dateOnly || !weights.isEmpty)
            .alert("New exercise", isPresented: $adding) {
                TextField("Exercise name", text: $customName).textInputAutocapitalization(.sentences)
                Button("Cancel", role: .cancel) {}
                Button("Add") {
                    add(LiftTarget(id: "custom." + UUID().uuidString, name: newName))
                }.disabled(!canAdd || newName.count > 60)
            } message: {
                Text("Choose a unique name up to 60 characters.")
            }
            .alert("Replace this workout?", isPresented: Binding(
                get: { preset != nil }, set: { if !$0 { preset = nil } }
            ), presenting: preset) { choice in
                Button("Replace", role: .destructive) {
                    expanded = nil
                    weights.removeAll()
                    plan = GymPlan.standard(choice, week: day.week)
                }
                Button("Cancel", role: .cancel) {}
            } message: { choice in
                Text("Start over with the \(choice.rawValue) plan for week \(day.week). This clears the current exercise list and targets.")
            }
            .alert("Couldn’t save the workout", isPresented: $conflict) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Check your targets or reopen the editor to see the latest logged sets. Your previous workout is still saved.")
            }
        }
    }

    private var details: some View {
        Section {
            TextField(plan.focus.rawValue, text: Binding(
                get: { plan.title }, set: { plan.title = String($0.prefix(60)) }
            )).font(.headline).accessibilityLabel("Workout name")
            if !hasProgress {
                Menu {
                    Button("Restore \(weekday) default") {
                        preset = GymFocus.schedule[GymBook.weekday(day.date)]
                    }
                    Divider()
                    ForEach(GymFocus.allCases, id: \.self) { focus in
                        Button(focus.rawValue) { preset = focus }
                    }
                } label: {
                    Label("Presets & reset", systemImage: "square.stack")
                }
            }
        } header: {
            Text(day.date, format: .dateTime.weekday(.wide).month(.abbreviated).day())
        } footer: {
            if hasProgress { Text("Your logged sets and unfinished reps stay with this date.") }
        }.listRowBackground(ZA.panel)
    }

    private var exercises: some View {
        Section {
            ForEach(plan.exercises) { item in
                let locked = day.count(item.move) + (day.drafts?[item.id] == nil ? 0 : 1)
                DisclosureGroup(isExpanded: Binding(
                    get: { expanded == item.id }, set: { expanded = $0 ? item.id : nil }
                )) {
                    targets(item, locked: locked)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.move.name).font(.headline).foregroundColor(.white)
                        if invalid(item) {
                            Text("Check weight").foregroundColor(ZA.orange).font(.subheadline)
                        } else {
                            Text(summary(item)).foregroundColor(ZA.muted).font(.subheadline)
                        }
                    }.padding(.vertical, 4)
                }
            }
            Menu {
                Button { customName = ""; adding = true } label: {
                    Label("Custom exercise", systemImage: "square.and.pencil")
                }
                Divider()
                ForEach(GymMove.library) { move in
                    Button(move.name) {
                        add(LiftTarget(id: move.id, sets: move.sets(week: day.week, light: plan.focus == .light)))
                    }.disabled(plan.exercises.contains { $0.id == move.id })
                }
            } label: { Label("Add exercise", systemImage: "plus.circle.fill") }
        } header: { Text("Strength") } footer: {
            if !plan.exercises.isEmpty { Text("Open an exercise to change its targets or move it in the list.") }
        }.listRowBackground(ZA.panel)
    }

    @ViewBuilder private func targets(_ item: LiftTarget, locked: Int) -> some View {
        Stepper("Sets · \(item.sets)", value: Binding(
            get: { item.sets }, set: { value in change(item) { $0.sets = value } }
        ), in: max(1, locked)...max(20, locked))
        let suggested = item.move
        Stepper(value: Binding(
            get: { item.reps ?? suggested.reps.lowerBound },
            set: { value in change(item) { $0.reps = value } }
        ), in: 1...99) {
            Text(item.reps.map { "\($0) \(item.move.unit)" } ?? suggested.target)
        }
        if item.reps != nil {
            Button("Use suggested \(suggested.target)") { change(item) { $0.reps = nil } }
                .font(.subheadline).buttonStyle(.borderless)
        }
        HStack {
            Text("Target weight")
            Spacer()
            TextField("Optional", text: Binding(
                get: { weightText(item) }, set: { weights[item.id] = $0 }
            )).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                .frame(maxWidth: 106).accessibilityLabel("Target weight in pounds")
            Text("lb").foregroundColor(ZA.muted)
        }
        if invalid(item) {
            Text("Enter a weight above 0 and below 10,000 lb or leave it blank.")
                .font(.footnote).foregroundColor(ZA.orange)
        }
        HStack(spacing: 6) {
            Button { shift(item, by: -1) } label: {
                Image(systemName: "arrow.up").frame(width: 44, height: 44)
            }.disabled(item.id == plan.exercises.first?.id).accessibilityLabel("Move earlier")
            Button { shift(item, by: 1) } label: {
                Image(systemName: "arrow.down").frame(width: 44, height: 44)
            }.disabled(item.id == plan.exercises.last?.id).accessibilityLabel("Move later")
            Spacer()
            Button("Remove", role: .destructive) {
                expanded = nil
                weights[item.id] = nil
                plan.exercises.removeAll { $0.id == item.id }
            }.disabled(locked > 0)
        }.buttonStyle(.borderless)
        if locked > 0 {
            Text("This exercise has saved progress. Keep at least \(locked) \(locked == 1 ? "set" : "sets").")
                .font(.footnote).foregroundColor(ZA.muted)
        }
    }

    private var cardio: some View {
        Section("Cardio") {
            Picker("Duration", selection: Binding(
                get: { plan.cardioMinutes.map { $0 > 0 ? 1 : 0 } ?? -1 },
                set: { n in plan.cardioMinutes = n < 0 ? nil : (n == 0 ? 0 : 10 + 5 * day.week) }
            )) {
                Text("Follow plan").tag(-1)
                Text("Off").tag(0)
                Text("Custom").tag(1)
            }.pickerStyle(.segmented)
            if let minutes = plan.cardioMinutes, minutes > 0 {
                Stepper("\(minutes) minutes", value: Binding(
                    get: { minutes }, set: { plan.cardioMinutes = $0 }
                ), in: 5...300, step: 5)
            }
        }.listRowBackground(ZA.panel)
    }

    private var schedule: some View {
        Section {
            Picker("Apply changes", selection: $scope) {
                Text("This date only").tag(Scope.dateOnly)
                Text("Every \(weekday)").tag(Scope.weekly)
                if repeating { Text("Stop repeating").tag(Scope.stop) }
            }
        } footer: {
            switch scope {
            case .dateOnly: Text("Other dates keep their workouts.")
            case .weekly: Text("Repeat these targets each \(weekday) starting on this date. Logged sets stay on their original dates.")
            case .stop: Text("Save this date and return future \(weekday) workouts to the regular plan.")
            }
        }.listRowBackground(ZA.panel)
    }

    private func weightText(_ item: LiftTarget) -> String {
        weights[item.id] ?? GymDraft.format(item.pounds)
    }
    private func weight(_ item: LiftTarget) -> Double? {
        guard let text = weights[item.id] else { return item.pounds }
        return GymDraft(load: text).pounds
    }
    private func invalid(_ item: LiftTarget) -> Bool {
        !GymDraft(load: weightText(item)).validLoad
    }
    private var badWeight: Bool { plan.exercises.contains { invalid($0) } }
    private func summary(_ item: LiftTarget) -> String {
        let target = item.reps.map { "\($0) \(item.move.unit)" } ?? item.move.target
        let load = weight(item).map { " · \($0.formatted()) lb" } ?? ""
        return "\(item.sets) × \(target)\(load)"
    }

    private func add(_ item: LiftTarget) {
        guard !plan.exercises.contains(where: { $0.id == item.id }) else { return }
        if plan.exercises.isEmpty && plan.focus == .rest && (plan.title.isEmpty || plan.title == plan.focus.rawValue) {
            plan.title = "Strength"
        }
        plan.exercises.append(item)
        expanded = item.id
    }
    private func change(_ item: LiftTarget, edit: (inout LiftTarget) -> Void) {
        guard let index = plan.exercises.firstIndex(where: { $0.id == item.id }) else { return }
        edit(&plan.exercises[index])
    }
    private func shift(_ item: LiftTarget, by delta: Int) {
        guard let index = plan.exercises.firstIndex(where: { $0.id == item.id }),
              plan.exercises.indices.contains(index + delta) else { return }
        withAnimation { plan.exercises.swapAt(index, index + delta) }
    }
    private func save() {
        guard !badWeight else { return }
        var edited = plan
        edited.title = plan.title.trimmingCharacters(in: .whitespacesAndNewlines)
        for (index, item) in plan.exercises.enumerated() { edited.exercises[index].pounds = weight(item) }
        if studio.setPlan(edited, date: day.date, repeatWeekly: scope == .weekly, stopRepeating: scope == .stop) {
            dismiss()
        } else { conflict = true }
    }
}

/// Reach future plans and older sessions outside the seven-day strip.
struct CalendarWorkoutPicker: View {
    @EnvironmentObject private var studio: Studio
    @State private var date = Date()
    @State private var editing = false
    @State private var logging = false
    var body: some View {
        Section("Choose any date") {
            DatePicker("Date", selection: $date, displayedComponents: .date)
            Button("Edit workout") { editing = true }
                .sheet(isPresented: $editing) { WorkoutEditor(day: studio.book.day(date)) }
            if Calendar.current.startOfDay(for: date) <= Calendar.current.startOfDay(for: Date()) {
                Button("Set log") { logging = true }
                    .sheet(isPresented: $logging) { SetLedger(date: date) }
            }
        }
    }
}
