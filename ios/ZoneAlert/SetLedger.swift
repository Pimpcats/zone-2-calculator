import SwiftUI

/// Both the live coach and the set editor use the same rep + load controls.
struct RepCounter: View {
    let move: GymMove
    let goal: Int
    @Binding var draft: GymDraft
    @FocusState private var typing: Bool

    var body: some View {
        VStack(spacing: 9) {
            HStack(spacing: 6) {
                HStack(spacing: 4) {
                    TextField("Weight", text: $draft.load)
                        .keyboardType(.decimalPad).focused($typing)
                        .font(.headline.monospacedDigit()).frame(maxWidth: 88, minHeight: 42)
                        .accessibilityLabel("Weight used, in pounds. Optional.")
                    Text("lb").font(.subheadline).foregroundColor(ZA.muted)
                }.padding(.horizontal, 10).background(ZA.panel, in: RoundedRectangle(cornerRadius: 13))
                Spacer(minLength: 2)
                if typing {
                    Button("Done") { typing = false }.frame(minHeight: 44)
                } else {
                    Button { mark(draft.reps - 1) } label: {
                        Image(systemName: "minus").frame(width: 42, height: 44)
                    }.disabled(draft.reps == 0).accessibilityLabel("Subtract one \(unit)")
                    Text("\(draft.reps) \(move.unit)").font(.headline.monospacedDigit())
                        .lineLimit(1).minimumScaleFactor(0.7)
                    Button { mark(draft.reps + 1) } label: {
                        Image(systemName: "plus").frame(width: 44, height: 44)
                            .background(ZA.raised, in: Circle())
                    }.disabled(draft.reps == 99).accessibilityLabel("Count one \(unit)")
                }
            }
            if !draft.validLoad {
                Text("Enter a positive weight under 10,000 lb or leave it blank.")
                    .font(.caption).foregroundColor(ZA.orange)
            }
            if !typing {
                if move.id != "plank" {
                    // Each tap records all reps through that number. A repeat tap undoes one.
                    ScrollViewReader { proxy in
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(1...max(goal, move.reps.upperBound, draft.reps), id: \.self) { n in
                                    Button {
                                        mark(n == draft.reps ? n - 1 : n)
                                    } label: {
                                        Text("\(n)").font(.subheadline.bold().monospacedDigit())
                                            .foregroundColor(draft.reps >= n ? ZA.ink : .white)
                                            .frame(width: 37, height: 37)
                                            .background(draft.reps >= n ? ZA.lime : ZA.raised, in: Circle())
                                            .frame(height: 44).contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain).id(n)
                                    .accessibilityLabel("Count through \(n) \(move.unit)")
                                    .accessibilityValue(draft.reps >= n ? "Done" : "Pending")
                                }
                            }
                        }
                        .onChange(of: draft.reps) { count in
                            if count > 0 { proxy.scrollTo(count) }
                        }
                        .onAppear { if draft.reps > 0 { proxy.scrollTo(draft.reps, anchor: .center) } }
                    }
                }
                HStack {
                    Text(move.id == "plank" ? "Adjust seconds held" : "Tap the last rep completed")
                        .font(.caption).foregroundColor(ZA.muted)
                    Spacer()
                    Button("Use \(goal) \(move.unit)") { mark(goal) }
                        .font(.subheadline.bold()).frame(minHeight: 32)
                }
            }
        }
    }

    private var unit: String { move.id == "plank" ? "second" : "rep" }
    private func mark(_ count: Int) {
        draft.mark(count)
        UISelectionFeedbackGenerator().selectionChanged()
    }
}

/// This sheet uses the date as the source of truth, so a correction immediately
/// updates the session guide, completion dial and training history.
struct SetLedger: View {
    let date: Date
    @EnvironmentObject private var studio: Studio
    @Environment(\.dismiss) private var dismiss
    @State private var editing: Entry?
    @State private var editPlan = false
    private var day: GymDay { studio.book.day(date) }

    private struct Entry: Identifiable {
        let id = UUID()
        let move: GymMove
        let index: Int?
        let number: Int
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(day.title).font(.title2.bold())
                            Text(date, style: .date).foregroundColor(ZA.muted)
                        }
                        Spacer()
                        if day.planned > 0 { SetDial(day: day) }
                    }
                    Button("Edit workout") { editPlan = true }
                } footer: {
                    Text("Tap a saved set to correct it, or log the next set. Leave weight blank for bodyweight exercises.")
                }.listRowBackground(ZA.panel)
                ForEach(day.moves) { move in
                    group(move)
                }
            }
            .scrollContentBackground(.hidden).background(ZA.ink)
            .navigationTitle("Set log").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
            .sheet(isPresented: $editPlan) { WorkoutEditor(day: day) }
            .sheet(item: $editing) { row in
                let previous = studio.book.latest(row.move, before: date)
                EditSet(day: day, move: row.move, index: row.index, number: row.number, previous: previous)
            }
        }.tint(ZA.lime)
    }

    private func group(_ move: GymMove) -> some View {
        let indices = day.sets.indices.filter { day.sets[$0].move == move.id }
        let draft = day.drafts?[move.id]
        return Section {
            ForEach(Array(indices.enumerated()), id: \.element) { n, index in
                let saved = day.sets[index]
                Button {
                    editing = Entry(move: move, index: index, number: n + 1)
                } label: {
                    HStack {
                        Image(systemName: "checkmark.circle.fill").foregroundColor(ZA.lime)
                        Text("Set \(n + 1)").fontWeight(.semibold)
                        Spacer()
                        Text(saved.description(for: move)).monospacedDigit()
                        Image(systemName: "pencil").foregroundColor(ZA.muted)
                    }.foregroundColor(.white).frame(minHeight: 38).contentShape(Rectangle())
                }
            }
            if indices.count < day.total(move) {
                Button {
                    editing = Entry(move: move, index: nil, number: indices.count + 1)
                } label: {
                    HStack {
                        Label("Log set \(indices.count + 1)", systemImage: "plus.circle")
                        Spacer()
                        if let draft {
                            Text("\(draft.reps) \(move.unit) so far").font(.caption)
                        }
                    }.frame(minHeight: 38)
                }
            }
        } header: {
            Text("\(move.name) · \(day.total(move)) × \(day.target(move))")
        }.listRowBackground(ZA.panel)
    }
}

private struct EditSet: View {
    let day: GymDay
    let move: GymMove
    let index: Int?
    let number: Int
    @State private var draft: GymDraft
    @State private var confirm = false
    @EnvironmentObject private var studio: Studio
    @Environment(\.dismiss) private var dismiss

    init(day: GymDay, move: GymMove, index: Int?, number: Int, previous: GymSet?) {
        self.day = day
        self.move = move
        self.index = index
        self.number = number
        if let index {
            let saved = day.sets[index]
            _draft = State(initialValue: GymDraft(reps: saved.reps, load: GymDraft.format(saved.pounds)))
        } else {
            _draft = State(initialValue: day.draft(move, previous: previous))
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text(move.name).font(.title.bold())
                    Text("Target · " + day.target(move)).studioCaption(day.focus.tint)
                    RepCounter(move: move, goal: day.goal(move), draft: $draft)
                    Button(index == nil ? "Log set" : "Save changes") {
                        guard let entry = draft.entry(for: move) else { return }
                        studio.update(day.date) { current in
                            if let index {
                                current.revise(index, with: entry)
                            } else {
                                current.warm = true
                                current.append(entry)
                            }
                        }
                        dismiss()
                    }.buttonStyle(StudioCTA()).disabled(draft.entry(for: move) == nil)
                    if index != nil || day.drafts?[move.id] != nil {
                        Button(index == nil ? "Clear unfinished set" : "Delete set", role: .destructive) {
                            confirm = true
                        }.frame(minHeight: 44)
                        .confirmationDialog("Remove this set?", isPresented: $confirm, titleVisibility: .visible) {
                            Button("Remove", role: .destructive) {
                                studio.update(day.date) { current in
                                    if let index { current.removeSet(index) }
                                    else { current.drafts?[move.id] = nil }
                                }
                                dismiss()
                            }
                        }
                    }
                }.padding(18)
            }
            .background(ZA.ink.ignoresSafeArea())
            .navigationTitle("Set \(number)").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
}
