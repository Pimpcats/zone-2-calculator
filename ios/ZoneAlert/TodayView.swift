import SwiftUI

struct TodayView: View {
    @EnvironmentObject private var studio: Studio
    @ObservedObject var vm: WorkoutViewModel
    @ObservedObject var store: WorkoutStore
    @AppStorage("za.cardioGoal") private var overrideMinutes = 0
    @AppStorage("workoutGoalMin") private var workoutGoal = 30
    @AppStorage("exerciseType") private var activity = ExerciseType.treadmill.rawValue
    @AppStorage("za.meals") private var meals = true
    @State private var preview: Int?
    @State private var session: SessionDate?
    @State private var planSettings = false
    @State private var editDate: LogDate?
    @State private var logDate: LogDate?
    @State private var showCardio = false

    private struct SessionDate: Identifiable { let id: Date }
    private var weekday: Int { GymBook.weekday(studio.now) }
    private var index: Int { preview ?? weekday }
    private var today: Bool { index == weekday }
    private func date(_ day: Int) -> Date {
        Calendar.current.date(byAdding: .day, value: day - weekday, to: studio.now) ?? studio.now
    }
    private var selected: GymDay { studio.book.day(date(index)) }
    private var menuWeek: Int { studio.book.menuWeek(date(index)) }
    private var goal: Int { selected.minutes(override: overrideMinutes) }
    private var doneMinutes: Int {
        let allowed = [ExerciseType.treadmill, .outdoorWalk, .outdoorRun, .outdoorBike, .indoorBike, .elliptical]
        let records = store.records.filter { r in
            Calendar.current.isDate(r.date, inSameDayAs: date(index)) &&
            allowed.contains(where: { $0.rawValue == r.exerciseType })
        }
        return Int(records.reduce(0) { $0 + $1.duration } / 60)
    }
    private var testing: Bool { vm.intervalActive || vm.recoveryTesting || vm.restingTesting || vm.ownzoneTesting }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    heading
                    dayStrip
                    if vm.active || testing || vm.duration > 0 {
                        Button {
                            studio.tab = testing ? .tests : .cardio
                        } label: {
                            Label(testing ? "Return to your test" : "Return to cardio  ·  " + WorkoutViewModel.clock(vm.duration),
                                  systemImage: "waveform.path.ecg")
                                .font(.headline).foregroundColor(ZA.lime)
                                .frame(maxWidth: .infinity, alignment: .leading).studioTile()
                        }.buttonStyle(.plain)
                    }
                    hero
                    if !selected.moves.isEmpty { exercises }
                    if goal > 0 { cardio }
                    if meals { menu }
                    tools
                    ProfileReminder()
                }
                .padding(.horizontal, 18).padding(.vertical, 14)
            }
            .background(ZA.ink.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .onChange(of: studio.now) { _ in preview = nil }
            .fullScreenCover(item: $session, onDismiss: {
                if studio.openCardioAfterStrength {
                    studio.openCardioAfterStrength = false
                    showCardio = true
                }
            }) { visit in
                LiftSession(date: visit.id)
            }
            .sheet(isPresented: $planSettings) {
                NavigationStack {
                    Form {
                        CalendarWorkoutPicker()
                        RoutineSettings()
                        Section("Your week") {
                            ForEach(0..<7, id: \.self) { i in
                                let item = studio.book.day(date(i))
                                HStack {
                                    Text(date(i), format: .dateTime.weekday(.abbreviated)).foregroundColor(ZA.muted)
                                    Text(item.title).fontWeight(.semibold)
                                    Spacer()
                                    if item.minutes(override: overrideMinutes) > 0 {
                                        Text("+ \(item.minutes(override: overrideMinutes)) min").font(.subheadline).foregroundColor(ZA.lime)
                                    }
                                }
                            }
                        }
                    }
                    .scrollContentBackground(.hidden).background(ZA.ink)
                    .navigationTitle("Your plan").navigationBarTitleDisplayMode(.inline)
                    .toolbar { Button("Done") { planSettings = false } }
                }
            }
            .sheet(item: $editDate) { item in WorkoutEditor(day: studio.book.day(item.id)) }
            .sheet(item: $logDate) { item in SetLedger(date: item.id) }
            .confirmationDialog("Choose cardio", isPresented: $showCardio, titleVisibility: .visible) {
                Button("Treadmill · \(goal) min") { begin(.treadmill) }
                Button("Indoor bike · \(goal) min") { begin(.indoorBike) }
                Button("Outdoor walk · \(goal) min") { begin(.outdoorWalk) }
            } message: {
                Text("This sets the timer goal. Check your settings, warm up gently, then tap Start. Finish with five easy minutes.")
            }
        }
    }

    private func begin(_ type: ExerciseType) {
        if !vm.active && vm.duration == 0 {
            workoutGoal = goal
            activity = type.rawValue
        }
        studio.tab = .cardio
    }

    private var heading: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Image(systemName: "waveform.path.ecg").font(.subheadline.bold())
                    Text("Zone Alert").studioCaption(ZA.lime)
                }.foregroundColor(ZA.lime)
                Text(today ? "Today" : date(index).formatted(.dateTime.weekday(.wide)))
                    .font(.system(.largeTitle, design: .rounded).weight(.bold))
            }
            Spacer()
            Button { planSettings = true } label: {
                HStack(spacing: 8) {
                    Text("Week \(studio.book.week(studio.now))").font(.subheadline.bold())
                    Image(systemName: "slider.horizontal.3")
                }.foregroundColor(.white).padding(.horizontal, 14).frame(minHeight: 44)
                    .background(ZA.panel, in: Capsule())
            }.accessibilityLabel("Week \(studio.book.week(studio.now)), edit routine")
        }
    }

    private var dayStrip: some View {
        HStack(spacing: 3) {
            ForEach(0..<7, id: \.self) { day in
                let item = studio.book.day(date(day))
                let active = day == index
                Button { preview = day == weekday ? nil : day } label: {
                    VStack(spacing: 6) {
                        Text(date(day), format: .dateTime.weekday(.narrow)).font(.caption.bold())
                        Text(date(day), format: .dateTime.day()).font(.headline.monospacedDigit())
                        if item.finished {
                            Image(systemName: "checkmark").font(.system(size: 10, weight: .black)).frame(height: 10)
                        } else {
                            Circle().fill(active ? ZA.ink : (day == weekday ? ZA.lime : ZA.raised))
                                .frame(width: 5, height: 5).frame(height: 10)
                        }
                    }
                    .foregroundColor(active ? ZA.ink : day == weekday ? ZA.lime : ZA.muted)
                    .frame(maxWidth: .infinity).padding(.vertical, 9)
                    .background(active ? ZA.lime : Color.clear, in: Capsule())
                    .contentShape(Rectangle())
                }.buttonStyle(.plain)
                .accessibilityLabel(date(day).formatted(.dateTime.weekday(.wide).month().day()) + ", " + item.title)
                .accessibilityValue(item.finished ? "Strength complete" : (active ? "Selected" : ""))
            }
        }
    }

    private var hero: some View {
        let d = selected
        let tint = d.focus.tint
        return VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(d.finished ? "Strength complete" : (today ? "Today's plan" : "Preview")).studioCaption(tint)
                Spacer()
                Button { editDate = LogDate(id: d.date) } label: {
                    Label("Edit workout", systemImage: "slider.horizontal.3").font(.subheadline.bold())
                }.tint(tint).frame(minHeight: 44)
            }
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(d.title).font(.system(.largeTitle, design: .rounded).bold()).minimumScaleFactor(0.8)
                    if d.planned > 0 {
                        Text("\(d.moves.count) exercises" + (goal > 0 ? "  ·  \(goal) min cardio" : "  ·  Easy pace"))
                            .font(.subheadline.weight(.medium)).foregroundColor(ZA.muted)
                        Text(d.planned == d.moves.count ? "One set per exercise" : "Leave two reps in reserve")
                            .font(.footnote).foregroundColor(ZA.muted)
                    } else {
                        Text(goal > 0 ? "Cardio only · \(goal) min" : "Take the day off or enjoy an easy walk.").foregroundColor(ZA.muted)
                    }
                }
                Spacer(minLength: 0)
                if d.planned > 0 {
                    SetDial(day: d)
                } else {
                    Image(systemName: "leaf.fill").font(.system(size: 58)).foregroundColor(tint)
                }
            }
            if !today {
                Button("Back to today") { preview = nil }.buttonStyle(StudioCTA(tint: tint))
            } else if d.planned == 0 {
                Button(goal > 0 ? "Set up cardio" : "Open cardio") { if goal > 0 { openCardio() } else { studio.tab = .cardio } }.buttonStyle(StudioCTA(tint: tint))
            } else if d.finished && goal > doneMinutes {
                Button { openCardio() } label: { Label("Continue to cardio", systemImage: "figure.walk") }
                    .buttonStyle(StudioCTA(tint: tint))
            } else if d.finished {
                Button("See progress") { studio.tab = .progress }.buttonStyle(StudioCTA(tint: tint))
            } else {
                Button { session = SessionDate(id: studio.now) } label: {
                    Label(d.warm ? "Resume workout" : "Start workout", systemImage: "play.fill")
                }.buttonStyle(StudioCTA(tint: tint)).disabled(vm.active || testing)
            }
        }
        .padding(20)
        .background {
            ZStack(alignment: .trailing) {
                LinearGradient(colors: [ZA.panel, tint.opacity(0.105)], startPoint: .bottomLeading, endPoint: .topTrailing)
                Canvas { ctx, size in
                    for i in 0..<14 {
                        let r = CGFloat(i * 9 + 56)
                        let box = CGRect(x: size.width - r - 26, y: 24 - r * 0.75, width: 2 * r, height: 2 * r)
                        ctx.stroke(Path(ellipseIn: box), with: .color(tint.opacity(0.08)), lineWidth: 0.75)
                    }
                }
            }.clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        }
    }

    private var exercises: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Strength").font(.title2.bold())
                Spacer()
                if index <= weekday {
                    Button { logDate = LogDate(id: selected.date) } label: {
                        Label("Set log", systemImage: "checklist").font(.subheadline.bold())
                    }.frame(minHeight: 44)
                }
            }
            VStack(spacing: 0) {
                ForEach(selected.moves) { move in
                    NavigationLink {
                        MoveGuide(move: move, day: selected)
                    } label: {
                        HStack(spacing: 12) {
                            let count = selected.count(move)
                            let total = selected.total(move)
                            Image(systemName: count == total ? "checkmark.circle.fill" : count == 0 ? "circle" : "circle.lefthalf.filled")
                                .foregroundColor(count == 0 ? ZA.muted : ZA.lime).font(.title3)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(move.name).font(.headline)
                                Text("\(total) × \(selected.target(move))" +
                                     (selected.prescription(move)?.pounds.map { " · \($0.formatted()) lb" } ?? ""))
                                    .font(.subheadline).foregroundColor(ZA.muted)
                                if let draft = selected.drafts?[move.id], draft.reps > 0 {
                                    Text("\(draft.reps) \(move.unit) in progress").font(.caption.bold()).foregroundColor(ZA.lime)
                                } else if let last = selected.sets.last(where: { $0.move == move.id }) {
                                    Text("Set \(count) · " + last.description(for: move)).font(.caption.bold()).foregroundColor(ZA.lime)
                                }
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption.bold()).foregroundColor(ZA.muted)
                        }.multilineTextAlignment(.leading).padding(.vertical, 13).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                    if move.id != selected.moves.last?.id { Divider() }
                }
            }.padding(.horizontal, 16).background(ZA.panel, in: RoundedRectangle(cornerRadius: 20))
        }
    }

    private func openCardio() {
        if testing { studio.tab = .tests }
        else if vm.active || vm.duration > 0 { studio.tab = .cardio }
        else { showCardio = true }
    }

    private var cardio: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Zone 2 cardio", systemImage: "figure.walk").font(.headline)
                Spacer()
                Text("\(goal) min").foregroundColor(ZA.lilac).bold()
            }
            Text("Walk or cycle at a pace where you can talk but singing feels hard. Slow down if talking gets difficult. Finish with 5 easy minutes.")
                .font(.subheadline).foregroundColor(ZA.muted)
            if doneMinutes > 0 {
                Label("\(doneMinutes) min of cardio saved", systemImage: doneMinutes >= goal ? "checkmark.circle.fill" : "clock")
                    .foregroundColor(ZA.lime).font(.subheadline.bold())
            }
            if today {
                Button(doneMinutes > 0 ? "View cardio" : "Set up cardio") {
                    if doneMinutes > 0 { studio.tab = .cardio } else { openCardio() }
                }.font(.headline).frame(minHeight: 36).tint(ZA.lilac)
            }
        }.studioTile()
    }

    private var menu: some View {
        NavigationLink {
            FuelView(week: menuWeek, day: index)
        } label: {
            HStack(spacing: 14) {
                Image(systemName: "fork.knife").font(.title2).foregroundColor(ZA.orange)
                VStack(alignment: .leading, spacing: 5) {
                    Text("Meals & groceries").font(.headline)
                    Text(FuelMenu.lunchName(week: menuWeek, day: index)).font(.subheadline).foregroundColor(ZA.muted)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundColor(ZA.orange)
            }.multilineTextAlignment(.leading).studioTile()
        }.buttonStyle(.plain)
    }

    private var tools: some View {
        Button {
            studio.advancedTests = false
            studio.tab = .tests
        } label: {
            HStack(spacing: 14) {
                Image(systemName: "figure.walk.circle").font(.title2).foregroundColor(ZA.lilac)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Walk Test").font(.headline)
                    Text("Find a comfortable treadmill pace").font(.subheadline).foregroundColor(ZA.muted)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundColor(ZA.lilac)
            }.multilineTextAlignment(.leading).studioTile()
        }.buttonStyle(.plain).disabled(testing)
    }
}

struct SetDial: View {
    let day: GymDay
    var body: some View {
        ZStack {
            Circle().fill(ZA.ink.opacity(0.75))
            ForEach(0..<day.planned, id: \.self) { i in
                let unit = 1.0 / CGFloat(max(1, day.planned))
                let gap = min(0.013, unit / 5)
                Circle().trim(from: CGFloat(i) * unit + gap, to: CGFloat(i + 1) * unit - gap)
                    .stroke(i < day.sets.count ? day.focus.tint : day.focus.tint.opacity(0.26),
                            style: StrokeStyle(lineWidth: 7, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            VStack(spacing: 1) {
                Text("\(day.sets.count)/\(day.planned)").font(.system(.title2, design: .rounded).bold()).monospacedDigit()
                Text("SETS").font(.caption2.bold()).foregroundColor(ZA.muted)
            }.minimumScaleFactor(0.65)
        }.frame(width: 88, height: 88).accessibilityElement(children: .ignore)
            .accessibilityLabel("\(day.sets.count) of \(day.planned) sets completed")
    }
}
