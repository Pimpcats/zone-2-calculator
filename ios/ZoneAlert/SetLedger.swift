import SwiftUI

/// One-tap counting and direct load entry in the guided session.
struct RepCounter: View {
    let move: GymMove
    let goal: Int
    @Binding var draft: GymDraft
    @FocusState private var typing: Bool

    var body: some View {
        VStack(spacing: 9) {
            HStack(spacing: 6) {
                if !move.isHomeGlute {
                    HStack(spacing: 4) {
                        TextField("Weight", text: $draft.load)
                            .keyboardType(.decimalPad).focused($typing)
                            .font(.headline.monospacedDigit()).frame(maxWidth: 88, minHeight: 42)
                            .accessibilityLabel("Weight used, in pounds. Optional.")
                        Text("lb").font(.subheadline).foregroundColor(ZA.muted)
                    }.padding(.horizontal, 10).background(ZA.panel, in: RoundedRectangle(cornerRadius: 13))
                } else {
                    Image(systemName: "timer").foregroundColor(ZA.muted)
                }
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
                if move.unit != "sec" {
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
                    Text(move.unit == "sec" ? "Adjust seconds" : "Tap the last rep completed")
                        .font(.caption).foregroundColor(ZA.muted)
                    Spacer()
                    Button("Use \(goal) \(move.unit)") { mark(goal) }
                        .font(.subheadline.bold()).frame(minHeight: 32)
                }
            }
        }
    }

    private var unit: String { move.unit == "sec" ? "second" : "rep" }
    private func mark(_ count: Int) {
        draft.mark(count)
        UISelectionFeedbackGenerator().selectionChanged()
    }
}

/// The same set rows appear on Today, in the guided workout and in Progress.
/// A completed row stays in its original position if an earlier one is unchecked.
struct LiveSetList: View {
    let date: Date
    let move: GymMove
    var completedOnly = false
    var skipCurrent = false
    @EnvironmentObject private var studio: Studio
    private var day: GymDay { studio.book.day(date) }
    private var slots: [Int] {
        (0..<day.total(move)).filter {
            (!skipCurrent || $0 != day.firstOpen(move)) &&
                (!completedOnly || day.entry(move, slot: $0) != nil || day.hasDraft(move, slot: $0))
        }
    }

    var body: some View {
        if !slots.isEmpty {
            VStack(spacing: 5) {
                HStack {
                    Text("Set").frame(width: 28)
                    Text(move.isHomeGlute ? "" : "lb").frame(maxWidth: .infinity)
                    Text(move.unit).frame(width: 123)
                    Text("Done").frame(width: 42)
                }.font(.caption.weight(.semibold)).foregroundColor(ZA.muted)
                ForEach(slots, id: \.self) { slot in
                    LiveSetRow(date: date, move: move, slot: slot)
                }
            }
        }
    }
}

private struct LiveSetRow: View {
    let date: Date
    let move: GymMove
    let slot: Int
    @EnvironmentObject private var studio: Studio
    @State private var writing = ""
    @FocusState private var typing: Bool
    private var day: GymDay { studio.book.day(date) }
    private var previous: GymSet? { studio.book.latest(move, before: date) }
    private var done: Bool { day.entry(move, slot: slot) != nil }
    private var value: GymDraft { day.rowDraft(move, slot: slot, previous: previous) }
    private var invalid: Bool { !GymDraft(load: typing ? writing : value.load).validLoad }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text("\(slot + 1)").font(.subheadline.bold()).frame(width: 28)
                if !move.isHomeGlute {
                    TextField("—", text: Binding(
                        get: { typing ? writing : value.load },
                        set: { raw in
                            writing = raw
                            var updated = value
                            updated.load = raw
                            if updated.validLoad || !done { change(updated) }
                        }
                    ))
                    .keyboardType(.decimalPad).multilineTextAlignment(.center)
                    .focused($typing).textFieldStyle(.plain)
                    .font(.subheadline.bold().monospacedDigit()).minimumScaleFactor(0.7)
                    .frame(minWidth: 40, maxWidth: .infinity, minHeight: 40)
                    .background(ZA.ink.opacity(0.6), in: RoundedRectangle(cornerRadius: 10))
                    .onChange(of: typing) { focused in
                        if focused { writing = value.load }
                    }
                    .accessibilityLabel("Pounds for set \(slot + 1)")
                } else {
                    Text(move.sideLabel(slot: slot) ?? "")
                        .font(.subheadline.bold()).foregroundColor(ZA.lilac).lineLimit(1)
                        .minimumScaleFactor(0.7).frame(maxWidth: .infinity, alignment: .leading)
                }
                HStack(spacing: 0) {
                    Button { count(value.reps - 1) } label: {
                        Image(systemName: "minus").frame(width: 39, height: 42)
                    }.disabled(value.reps <= (done ? 1 : 0))
                        .accessibilityLabel("Subtract one from set \(slot + 1)")
                    Button {
                        if !done { count(value.reps == 0 ? day.goal(move) : 0) }
                    } label: {
                        Text(value.reps == 0 ? "0" : String(value.reps))
                            .font(.body.bold().monospacedDigit())
                            .frame(width: 45, height: 42)
                    }
                    .disabled(done).foregroundColor(done ? ZA.lime : .white)
                    .accessibilityLabel("\(value.reps) \(move.unit), set \(slot + 1)")
                    .accessibilityHint(done ? "" : "Toggle between zero and the goal")
                    Button { count(value.reps + 1) } label: {
                        Image(systemName: "plus").frame(width: 39, height: 42)
                    }.disabled(value.reps == 99)
                        .accessibilityLabel("Add one to set \(slot + 1)")
                }
                .font(.subheadline.weight(.bold))
                .background(ZA.raised, in: RoundedRectangle(cornerRadius: 11))
                Button {
                    typing = false
                    let last = previous
                    studio.update(date) { $0.toggleRow(move, slot: slot, previous: last) }
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                } label: {
                    Image(systemName: done ? "checkmark.circle.fill" : "circle")
                        .font(.title2.weight(.medium)).foregroundColor(done ? ZA.lime : ZA.muted)
                        .frame(width: 42, height: 44).contentShape(Rectangle())
                }
                .disabled(invalid && !done)
                .accessibilityLabel(done ? "Reopen set \(slot + 1)" : "Complete set \(slot + 1)")
                .accessibilityHint(!done && value.reps == 0 ? "Logs the planned \(day.goal(move)) \(move.unit)" : "")
            }
            .buttonStyle(.plain)
            if invalid {
                Text("Use a positive weight under 10,000 lb or leave it blank.").font(.caption).foregroundColor(ZA.orange)
            }
            if typing || (!done && day.hasDraft(move, slot: slot)) {
                HStack {
                    if !done && day.hasDraft(move, slot: slot) {
                        Button("Clear set \(slot + 1)") {
                            typing = false
                            studio.update(date) { $0.clearRow(move, slot: slot) }
                        }.foregroundColor(ZA.muted)
                    }
                    Spacer()
                    if typing { Button("Done") { typing = false }.disabled(invalid) }
                }.font(.footnote.bold()).frame(minHeight: 32).buttonStyle(.borderless)
            }
        }
    }

    private func change(_ draft: GymDraft) {
        studio.update(date) { $0.changeRow(draft, move: move, slot: slot) }
    }
    private func count(_ reps: Int) {
        var updated = value
        updated.mark(reps)
        change(updated)
    }
}
