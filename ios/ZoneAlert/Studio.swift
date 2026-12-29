import SwiftUI

enum ZA {
    static let ink = Color(red: 0.042, green: 0.052, blue: 0.061)
    static let panel = Color(red: 0.100, green: 0.117, blue: 0.130)
    static let raised = Color(red: 0.155, green: 0.177, blue: 0.190)
    static let muted = Color(red: 0.685, green: 0.723, blue: 0.745)
    static let lime = Color(red: 0.795, green: 0.976, blue: 0.365)
    static let lilac = Color(red: 0.742, green: 0.690, blue: 1)
    static let orange = Color(red: 1, green: 0.632, blue: 0.423)
}

enum AppSection: Hashable { case today, cardio, tests, progress, settings }

final class Studio: ObservableObject {
    @Published var tab: AppSection = .today
    @Published var advancedTests = false
    @Published private(set) var book: GymBook
    @Published var now = Date()
    @Published var openCardioAfterStrength = false
    private let key = "za.strength.v1"

    init() {
        let data = UserDefaults.standard.data(forKey: key) ?? Data()
        book = (try? JSONDecoder().decode(GymBook.self, from: data)) ?? GymBook(anchor: Date())
        persist()
    }

    func update(_ date: Date, _ edit: (inout GymDay) -> Void) {
        var day = book.day(date)
        edit(&day)
        book.save(day)
        persist()
    }
    func setPlan(_ plan: GymPlan, date: Date, repeatWeekly: Bool, stopRepeating: Bool) -> Bool {
        guard book.setPlan(plan, date: date, repeatWeekly: repeatWeekly, stopRepeating: stopRepeating) else { return false }
        persist()
        return true
    }

    func chooseWeek(_ n: Int) {
        book.anchor = Calendar.current.date(byAdding: .weekOfYear, value: 1 - n, to: now) ?? now
        persist()
    }
    private func persist() {
        if let data = try? JSONEncoder().encode(book) { UserDefaults.standard.set(data, forKey: key) }
    }
    func refreshDay() {
        if !Calendar.current.isDateInToday(now) { now = Date() }
    }
}

struct ProfileReminder: View {
    @EnvironmentObject private var studio: Studio
    @AppStorage("za.profileReviewed") private var confirmed = false
    var body: some View {
        if !confirmed {
            Button { studio.tab = .settings } label: {
                Label("Check your profile before using heart-rate and calorie estimates.", systemImage: "person.crop.circle")
                    .font(.subheadline.weight(.medium)).multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(14)
                    .background(ZA.lilac.opacity(0.11), in: RoundedRectangle(cornerRadius: 16))
            }.buttonStyle(.plain).foregroundColor(ZA.lilac)
        }
    }
}

struct StudioCTA: ButtonStyle {
    var tint = ZA.lime
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.headline.bold()).foregroundColor(ZA.ink)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(tint, in: RoundedRectangle(cornerRadius: 17, style: .continuous))
            .scaleEffect(configuration.isPressed ? 0.98 : 1).opacity(enabled ? 1 : 0.45)
    }
}

extension View {
    func studioTile(_ color: Color = ZA.panel) -> some View {
        padding(17).background(color, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
    func studioCaption(_ color: Color = ZA.muted) -> some View {
        font(.caption.weight(.bold)).tracking(1.35).textCase(.uppercase).foregroundColor(color)
    }
}

extension GymFocus {
    var tint: Color {
        switch self {
        case .glutes, .light: return ZA.lime
        case .upper: return ZA.lilac
        case .core: return ZA.orange
        case .rest: return .mint
        }
    }
}

struct RoutineSettings: View {
    @EnvironmentObject private var studio: Studio
    @AppStorage("za.cardioGoal") private var goal = 0
    @AppStorage("za.restSeconds") private var seconds = 90
    @AppStorage("za.meals") private var meals = true

    var body: some View {
        Section {
            Picker("Training week", selection: Binding(get: { studio.book.week(studio.now) },
                                                       set: { studio.chooseWeek($0) })) {
                ForEach(1...4, id: \.self) { Text("Week \($0)").tag($0) }
            }
            Picker("Cardio per session", selection: $goal) {
                Text("Follow plan").tag(0)
                ForEach(Array(stride(from: 5, through: 60, by: 5)), id: \.self) { Text("\($0) min").tag($0) }
            }
            Picker("Rest between sets", selection: $seconds) {
                ForEach([60, 90, 120], id: \.self) { Text("\($0) sec").tag($0) }
            }
            Toggle("Show meal ideas", isOn: $meals)
        } header: { Text("Four-week routine") } footer: {
            Text("Weeks start Monday. The plan builds from 15 to 30 minutes of cardio in five-minute steps. Repeat a week whenever you need. Started sessions keep their original sets. After week 4, training stays level and the menus repeat.")
        }
    }
}

// A compact training log alongside the existing cardio and energy history.
struct LiftHistory: View {
    @EnvironmentObject private var studio: Studio
    @State private var expanded = false
    @State private var editing: LogDate?

    var body: some View {
        let log = studio.book.days.filter { !$0.sets.isEmpty }.sorted { $0.date > $1.date }
        let monday = GymBook.monday(studio.now)
        let week = log.filter { $0.date >= monday && $0.date < Calendar.current.date(byAdding: .day, value: 7, to: monday)! }
        VStack(alignment: .leading, spacing: 12) {
            Text("Strength this week").studioCaption(ZA.lime)
            HStack(alignment: .firstTextBaseline) {
                Text("\(week.filter { $0.finished }.count)").font(.largeTitle.bold())
                Text("sessions done").foregroundColor(ZA.muted)
                Spacer()
                Text("\(week.reduce(0) { $0 + $1.sets.count })").font(.title.bold())
                Text("sets").foregroundColor(ZA.muted)
            }
            if log.isEmpty {
                Text("Log a set in Today to start your strength history.").font(.subheadline).foregroundColor(ZA.muted)
            } else {
                DisclosureGroup("Training log", isExpanded: $expanded) {
                    ForEach(log, id: \.date) { day in
                        VStack(alignment: .leading, spacing: 8) {
                            Divider()
                            Button { editing = LogDate(id: day.date) } label: {
                                HStack {
                                    Text(day.title + " · " + day.date.formatted(date: .abbreviated, time: .omitted)).bold()
                                    Spacer()
                                    Label("Edit", systemImage: "pencil").font(.subheadline.bold()).foregroundColor(ZA.lime)
                                }.frame(minHeight: 44).contentShape(Rectangle())
                            }.buttonStyle(.plain)
                            ForEach(day.moves.filter { day.count($0) > 0 }) { move in
                                VStack(alignment: .leading) {
                                    Text(move.name).foregroundColor(ZA.muted)
                                    Text(day.sets.filter { $0.move == move.id }.map { $0.description(for: move) }.joined(separator: "   /   "))
                                }
                            }
                        }.font(.subheadline).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }.studioTile()
        .sheet(item: $editing) { item in SetLedger(date: item.id) }
    }
}

struct LogDate: Identifiable { let id: Date }

extension GymSet {
    func description(for exercise: GymMove) -> String {
        let load = pounds.map { "\($0.formatted()) lb × " } ?? ""
        return "\(load)\(reps) \(exercise.unit)"
    }
}
