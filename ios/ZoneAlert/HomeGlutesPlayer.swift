import SwiftUI
import AVFoundation
import UIKit

/// Follows the instructor's actual work and rest intervals, without relying on
/// video playback, network access or the general lifting rest preference.
struct HomeGlutesPlayer: View {
    let date: Date
    @EnvironmentObject private var studio: Studio
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @AppStorage("za.homeGlutes.voice") private var voice = true
    @State private var speaker = AVSpeechSynthesizer()
    @State private var clock: HomeGluteClock?
    @State private var lastTick: TimeInterval?
    @State private var preparation = 5
    @State private var priorIdle = false

    private var day: GymDay { studio.book.day(date) }
    private var running: Bool { lastTick != nil }
    private func time(_ value: Int) -> String { String(format: "%d:%02d", value / 60, value % 60) }

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Button("Close") { pause(); dismiss() }.frame(minHeight: 44)
                Spacer()
                Text("Home glutes").font(.headline)
                Spacer()
                Button {
                    voice.toggle()
                    if voice { announce() } else { speaker.stopSpeaking(at: .immediate) }
                } label: {
                    Image(systemName: voice ? "speaker.wave.2.fill" : "speaker.slash.fill")
                        .frame(width: 46, height: 44)
                }.accessibilityLabel(voice ? "Mute spoken cues" : "Turn on spoken cues")
            }
            if let clock, let step = clock.current {
                progress(clock)
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        interval(step, clock)
                        if let next = clock.next {
                            HStack(alignment: .center, spacing: 12) {
                                Image(systemName: "arrow.right.circle.fill").font(.title2).foregroundColor(ZA.lilac)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Up next").studioCaption()
                                    Text(title(next, after: step)).font(.headline)
                                }
                                Spacer()
                                Text("\(next.seconds)s").font(.headline.monospacedDigit()).foregroundColor(ZA.lilac)
                            }.studioTile()
                        }
                        let move = step.isRest ? (clock.next?.move ?? step.move) : step.move
                        ExerciseDiagram(id: move.id)
                        Text(move.instruction).font(.subheadline)
                        Label(move.sensation, systemImage: "scope").font(.subheadline).foregroundColor(ZA.muted)
                        Text("Completed sets log automatically. Pause whenever you need a break.")
                            .font(.footnote).foregroundColor(ZA.muted)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, 8)
                }.id(clock.position)
                Button {
                    if running { pause() } else { start() }
                } label: {
                    Label(running ? "Pause" : "Resume", systemImage: running ? "pause.fill" : "play.fill")
                }.buttonStyle(StudioCTA(tint: step.isRest ? ZA.lilac : ZA.lime))
            } else if clock != nil {
                Spacer()
                Image(systemName: "checkmark.circle.fill").font(.system(size: 70)).foregroundColor(ZA.lime)
                Text("Workout complete").font(.title.bold())
                Text("\(day.sets.count) sets saved to Progress").foregroundColor(ZA.muted)
                Spacer()
                Button("Back to Today") { dismiss() }.buttonStyle(StudioCTA())
            }
        }
        .padding(.horizontal, 18).padding(.bottom, 12)
        .foregroundColor(.white).tint(ZA.lime).background(ZA.ink.ignoresSafeArea())
        .interactiveDismissDisabled()
        .onAppear {
            guard clock == nil else { return }
            priorIdle = UIApplication.shared.isIdleTimerDisabled
            clock = HomeGluteClock(day: day)
            start()
        }
        .onChange(of: phase) { if $0 != .active { pause() } }
        .onDisappear {
            pause()
            speaker.stopSpeaking(at: .immediate)
            UIApplication.shared.isIdleTimerDisabled = priorIdle
        }
        .onReceive(Timer.publish(every: 0.2, on: .main, in: .common).autoconnect()) { _ in tick() }
    }

    private func progress(_ timer: HomeGluteClock) -> some View {
        VStack(spacing: 10) {
            HStack {
                Text("\(day.sets.count) / \(day.planned) sets").font(.subheadline.bold())
                Spacer()
                Text(time(timer.remaining) + " left").font(.subheadline.monospacedDigit()).foregroundColor(ZA.muted)
            }
            ProgressView(value: Double(timer.duration - timer.remaining), total: Double(max(1, timer.duration)))
                .tint(ZA.lime)
        }
    }

    private func interval(_ step: HomeGluteInterval, _ timer: HomeGluteClock) -> some View {
        let tint = step.isRest ? ZA.lilac : ZA.lime
        let side = step.move.sideLabel(slot: step.slot)
        let change = step.isRest && timer.next?.move.id == step.move.id
        let label = step.isRest ? (change ? "Switch sides" : "Rest") : step.move.name
        let cue = step.isRest ? (change ? "Get ready for the left side" : "Breathe and reset") : step.cue
        return VStack(alignment: .leading, spacing: 7) {
            Text(!running ? "Paused" : (preparation > 0 ? "Get ready" : label)).studioCaption(tint)
            HStack(alignment: .center) {
                Text(time(preparation > 0 ? preparation : timer.secondsLeft))
                    .font(.system(size: 72, weight: .bold, design: .rounded))
                    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.5).foregroundColor(tint)
                Spacer()
                if let side, !step.isRest {
                    Text(side).font(.headline.bold()).padding(.horizontal, 13).padding(.vertical, 8)
                        .background(tint.opacity(0.15), in: Capsule()).foregroundColor(tint)
                }
            }
            Text(cue).font(.system(.title2, design: .rounded).bold())
            if !running || preparation > 0 {
                Text(label).font(.subheadline).foregroundColor(ZA.muted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).studioTile(tint.opacity(0.085))
    }

    private func title(_ step: HomeGluteInterval, after prior: HomeGluteInterval?) -> String {
        if step.isRest { return step.seconds == 10 ? "Switch sides" : "Rest" }
        let cue = step.cue.replacingOccurrences(of: "+", with: "and")
        if prior?.move.id == step.move.id && prior?.slot == step.slot { return cue }
        if let side = step.move.sideLabel(slot: step.slot) { return "\(side) · \(cue)" }
        return cue
    }

    private func announce() {
        guard voice, running, let timer = clock, let step = timer.current else { return }
        let spoken = preparation > 0 ? "Get ready. " + step.move.name : title(step, after: nil)
        let cue = AVSpeechUtterance(string: spoken)
        cue.voice = AVSpeechSynthesisVoice(language: "en-US")
        speaker.stopSpeaking(at: .immediate)
        speaker.speak(cue)
    }

    private func start() {
        guard clock?.current != nil else { return }
        UIApplication.shared.isIdleTimerDisabled = true
        lastTick = ProcessInfo.processInfo.systemUptime
        announce()
    }

    private func pause() {
        guard running else { return }
        tick()
        lastTick = nil
        speaker.stopSpeaking(at: .immediate)
        UIApplication.shared.isIdleTimerDisabled = priorIdle
        if let clock, clock.elapsed > 0, clock.current?.isRest == false {
            studio.update(date) { clock.savePartial(in: &$0) }
        }
    }

    private func tick() {
        guard let last = lastTick, var timer = clock else { return }
        let seconds = Int(ProcessInfo.processInfo.systemUptime - last)
        guard seconds > 0 else { return }
        lastTick = last + Double(seconds)
        let lead = min(preparation, seconds)
        preparation -= lead
        let previous = timer.position
        if seconds > lead {
            var snapshot = day
            timer.advance(seconds: seconds - lead, day: &snapshot)
            if previous != timer.position { studio.update(date) { $0 = snapshot } }
            clock = timer
        }
        if timer.current == nil {
            lastTick = nil
            UIApplication.shared.isIdleTimerDisabled = priorIdle
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        } else if previous != timer.position || (lead > 0 && preparation == 0) {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            announce()
        }
    }
}
