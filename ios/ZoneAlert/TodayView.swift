import SwiftUI

struct TodayView: View {
    @EnvironmentObject private var studio: Studio
    @ObservedObject var vm: WorkoutViewModel
    @ObservedObject var store: WorkoutStore
    @AppStorage("za.cardioGoal") private var overrideMinutes = 0
    @AppStorage("workoutGoalMin") private var workoutGoal = 30
    @AppStorage("exerciseType") private var activity = ExerciseType.treadmill.rawValue
    @AppStorage("za.meals") private var meals = true
    @State private var preview: Date?
    @State private var session: SessionDate?
    @State private var timedSession: SessionDate?
    @State private var playing: WorkoutClip?
    @State private var planSettings = false
    @FocusState private var naming: Bool
    @State private var showCardio = false
    @State private var priorPlan: GymPlan?

    private struct SessionDate: Identifiable { let id: Date }
    private var shown: Date { preview ?? studio.now }
    private var index: Int { GymBook.weekday(shown) }
    private var today: Bool { Calendar.current.isDate(shown, inSameDayAs: studio.now) }
    private var weekday: Int { Calendar.current.isDate(GymBook.monday(shown), inSameDayAs: GymBook.monday(studio.now)) ? GymBook.weekday(studio.now) : -1 }
    private func date(_ day: Int) -> Date {
        Calendar.current.date(byAdding: .day, value: day - index, to: shown) ?? shown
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
                    exercises.id(Calendar.current.startOfDay(for: shown))
                    cardio
                    RepeatWorkout(date: shown)
                    if meals { menu }
                    tools
                    ProfileReminder()
                }
                .padding(.horizontal, 18).padding(.vertical, 14)
            }
            .background(ZA.ink.ignoresSafeArea())
            .scrollDismissesKeyboard(.interactively)
            .toolbar(.hidden, for: .navigationBar)
            .onChange(of: studio.now) { _ in preview = nil }
            .onChange(of: shown) { _ in priorPlan = nil; naming = false; playing = nil }
            .fullScreenCover(item: $timedSession) { visit in
                HomeGlutesPlayer(date: visit.id)
            }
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
                        RoutineSettings()
                        Section("Selected week") {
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
                }.foregroundColor(ZA.lime).lineLimit(1).minimumScaleFactor(0.7)
                Text(today ? "Today" : date(index).formatted(.dateTime.weekday(.abbreviated)))
                    .font(.system(.largeTitle, design: .rounded).weight(.bold)).lineLimit(1).minimumScaleFactor(0.65)
            }
            Spacer()
            DatePicker("Workout date", selection: Binding(get: { shown }, set: { preview = $0 }),
                       displayedComponents: .date).labelsHidden().datePickerStyle(.compact)
            Button { planSettings = true } label: {
                HStack(spacing: 8) {
                    Text("W\(studio.book.week(shown))").font(.subheadline.bold())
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
                Button { preview = day == weekday ? nil : date(day) } label: {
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

    private var canSwapWorkout: Bool {
        selected.sets.isEmpty && (selected.drafts ?? [:]).isEmpty
    }

    private func switchTo(_ plan: GymPlan) {
        guard canSwapWorkout else { return }
        playing = nil
        studio.update(shown) { current in
            let before = current.plan
            if current.apply(plan), before != plan { priorPlan = before }
        }
    }

    private func useHomeWorkout() {
        // Retain the day's cardio. A scheduled rest day has no automatic cardio.
        let minutes: Int? = selected.plan.cardioMinutes ?? (selected.focus.hasCardio ? nil : 0)
        switchTo(.homeGlutes(cardioMinutes: minutes))
    }

    private func sessionHint(_ day: GymDay) -> String {
        if day.plan.isOriginalHomeGlutes { return "14:50 including breaks" }
        if day.moves.contains(where: \.isHomeGlute) { return "Go at your own pace" }
        return day.planned == day.moves.count ? "One set per exercise" : "Leave two reps in reserve"
    }

    private var hero: some View {
        let d = selected
        let tint = d.focus.tint
        return VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(d.finished ? "Strength complete" : (today ? "Today's plan" : "Preview")).studioCaption(tint)
                Spacer()
                if naming {
                    Button("Done") { naming = false }.frame(minHeight: 36)
                } else if canSwapWorkout {
                    Menu {
                        ForEach(GymFocus.allCases, id: \.self) { preset in
                            Button(preset.rawValue) {
                                switchTo(.standard(preset, week: d.week))
                            }
                        }
                        Button("Home glutes · 16:16", action: useHomeWorkout)
                    } label: { Label("Preset", systemImage: "chevron.down").font(.subheadline.bold()).frame(minHeight: 36) }
                }
            }
            if let priorPlan, canSwapWorkout {
                Button("Undo preset") {
                    playing = nil
                    studio.update(shown) { _ = $0.apply(priorPlan) }
                    self.priorPlan = nil
                }
            }
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 5) {
                        TextField(d.focus.rawValue, text: Binding(get: { selected.plan.title }, set: { name in
                            studio.update(shown) { current in
                                var plan = current.plan
                                plan.title = String(name.prefix(60))
                                _ = current.apply(plan)
                            }
                        }), axis: .vertical)
                        .textFieldStyle(.plain).lineLimit(1...3).focused($naming)
                        .font(.system(.title, design: .rounded).bold()).accessibilityLabel("Workout name")
                        Button { naming = true } label: { Image(systemName: "pencil").foregroundColor(ZA.muted) }
                            .accessibilityLabel("Rename workout")
                    }
                    if d.planned > 0 {
                        Text("\(d.moves.count) exercises" + (goal > 0 ? "  ·  \(goal) min cardio" : ""))
                            .font(.subheadline.weight(.medium)).foregroundColor(ZA.muted)
                        Text(sessionHint(d))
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
            } else if d.plan.isOriginalHomeGlutes {
                Button {
                    playing = nil
                    timedSession = SessionDate(id: shown)
                } label: {
                    Label(d.sets.isEmpty ? "Start intervals" : "Resume intervals", systemImage: "timer")
                }.buttonStyle(StudioCTA(tint: tint)).disabled(vm.active || testing)
            } else {
                Button { playing = nil; session = SessionDate(id: studio.now) } label: {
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
            if selected.plan.isHomeGlutes || selected.focus == .glutes || selected.focus == .light {
                videoTile
            }
            Text("Strength").font(.title2.bold())
            if !selected.moves.isEmpty {
                Text(trackingHint)
                    .font(.footnote).foregroundColor(ZA.muted)
            }
            ForEach(selected.moves) { move in ExerciseCard(day: selected, move: move, playing: $playing) }
            ExerciseAdder(date: shown)
        }
    }

    private var trackingHint: String {
        if !today && shown > studio.now {
            return "Adjust the targets here. Set tracking opens on the day of the workout."
        }
        if selected.moves.contains(where: \.isHomeGlute) {
            return "Check a set at zero to log its target. Tap the number to fill it, then use + or − to adjust."
        }
        return "Tap + for each rep or check a set at zero to log the target. Tap a weight to change it."
    }

    private var videoTile: some View {
        let isHome = selected.plan.isHomeGlutes
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("getfitbyivana").font(.subheadline.weight(.semibold)).foregroundColor(ZA.lime)
                Spacer()
                Text("16:16").font(.caption.bold().monospacedDigit())
                    .padding(.vertical, 4).padding(.horizontal, 9).background(ZA.raised, in: Capsule())
            }
            Text(isHome ? "Follow along on video" : "Home glutes").font(.title3.bold())
            Text("5 moves · No equipment").font(.subheadline).foregroundColor(ZA.muted)
            HomeGlutesVideo(playing: $playing)
            if !isHome && canSwapWorkout {
                Button("Swap to home glutes", action: useHomeWorkout)
                    .font(.subheadline.bold()).foregroundColor(ZA.ink)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(ZA.lime, in: RoundedRectangle(cornerRadius: 14))
                    .accessibilityHint("Replaces strength exercises on this date and keeps the planned cardio")
            } else if isHome && !selected.plan.isOriginalHomeGlutes {
                Text("The video follows the original intervals. Start workout uses your edited targets.")
                    .font(.footnote).foregroundColor(ZA.muted)
            }
        }.studioTile()
    }

    private func openCardio() {
        if testing { studio.tab = .tests }
        else if vm.active || vm.duration > 0 { studio.tab = .cardio }
        else { showCardio = true }
    }

    private var cardio: some View {
        VStack(alignment: .leading, spacing: 12) {
            Stepper(value: Binding(get: { goal }, set: { minutes in
                studio.update(shown) { current in
                    var plan = current.plan
                    plan.cardioMinutes = minutes
                    _ = current.apply(plan)
                }
            }), in: 0...300, step: 5) {
                VStack(alignment: .leading, spacing: 4) {
                    Label("Zone 2 cardio", systemImage: "figure.walk").font(.headline)
                    Text(goal == 0 ? "Off" : "\(goal) min").foregroundColor(ZA.lilac).bold()
                }
            }
            if selected.custom?.cardioMinutes != nil {
                Button("Use plan duration") {
                    studio.update(shown) { current in
                        var plan = current.plan
                        plan.cardioMinutes = nil
                        _ = current.apply(plan)
                    }
                }.font(.footnote.bold())
            }
            Text("Walk or cycle at a pace where you can talk but singing feels hard. Slow down if talking gets difficult. Finish with 5 easy minutes.")
                .font(.subheadline).foregroundColor(ZA.muted)
            if doneMinutes > 0 {
                Label("\(doneMinutes) min of cardio saved", systemImage: doneMinutes >= goal ? "checkmark.circle.fill" : "clock")
                    .foregroundColor(ZA.lime).font(.subheadline.bold())
            }
            if today && goal > 0 {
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
