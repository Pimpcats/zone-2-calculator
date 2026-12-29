import Foundation

/// One logged set can contain two or three consecutive timed movements.
/// Keep the creator's on-screen countdown positions separate from training time.
struct HomeGluteSet {
    let videoStart: Int
    let steps: [String]
    var side: String? = nil

    static func bothSides(right: Int, left: Int, steps: [String]) -> [HomeGluteSet] {
        [HomeGluteSet(videoStart: right, steps: steps, side: "Right"),
         HomeGluteSet(videoStart: left, steps: steps, side: "Left")]
    }
}

extension GymMove {
    // getfitbyivana, 5 Simple Exercises. Jump to the start of each work interval.
    static let homeVideoID = "Ca0vcRmKToc"
    static let homeVideoURL = URL(string: "https://www.youtube.com/watch?v=\(homeVideoID)")!

    static let homeGlutes = [
        GymMove(id: "home.side", name: "Side-lying hip abduction", reps: 80...80,
                instruction: "Lie on your side with the bottom knee bent. Keep the top leg straight and lift it without rolling your hips back. Lower slowly.",
                sensation: "Feel the outer glute of the lifting leg. Keep your waist still and make the pulses small.",
                videoSets: HomeGluteSet.bothSides(right: 29, left: 121, steps: ["Side leg raises", "1 raise + 5 pulses"]),
                intervalCue: "Each side • 40s raises, then 40s of 1 raise + 5 pulses"),
        GymMove(id: "home.kick", name: "Donkey kickbacks", reps: 90...90,
                instruction: "Start on hands and knees. Keep one knee bent and lift that heel toward the ceiling. Keep your hips level and ribs down.",
                sensation: "Feel a squeeze in the glute of the lifting leg. Lower the lift if your back starts to arch.",
                videoSets: HomeGluteSet.bothSides(right: 223, left: 326, steps: ["Donkey kicks", "Double kicks", "Pulse at the top"]),
                intervalCue: "Each side • 30s kicks, 30s doubles, 30s pulses"),
        GymMove(id: "home.sumo", name: "Sumo squats", reps: 80...80,
                instruction: "Take a wide stance with toes turned slightly out. Bend your knees in line with your toes. Press through both feet to stand.",
                sensation: "Feel your glutes and inner thighs working together. Keep both heels planted during the pulses.",
                videoSets: [HomeGluteSet(videoStart: 439, steps: ["Sumo squats", "1 squat + 3 pulses"])],
                intervalCue: "40s squats, then 40s of 1 squat + 3 pulses"),
        GymMove(id: "home.hydrant", name: "Fire hydrants", reps: 90...90,
                instruction: "Start on hands and knees. Lift one bent knee out to the side. Lower with control and keep your chest facing the floor.",
                sensation: "Feel the side of the working hip. Use a smaller lift if you shift your weight or twist.",
                videoSets: HomeGluteSet.bothSides(right: 541, left: 644, steps: ["Fire hydrants", "Triple lifts", "Bent-leg hydrants"]),
                intervalCue: "Each side • 30s hydrants, 30s triples, 30s bent-leg lifts"),
        GymMove(id: "home.bridge", name: "Wide glute bridge", reps: 60...60,
                instruction: "Lie on your back with knees bent and feet planted wide. Lift your hips, gently open your knees and bring them back. Keep the last hold high enough to feel your glutes.",
                sensation: "Feel both glutes squeeze as you lift and the outer hips engage as your knees open. Keep your ribs down.",
                videoSets: [
                    HomeGluteSet(videoStart: 757, steps: ["1 bridge + 1 knee opening", "2 bridges + 2 knee openings"]),
                    HomeGluteSet(videoStart: 819, steps: ["3 bridges + 3 knee openings", "2 bridges + 2 knee openings"]),
                    HomeGluteSet(videoStart: 881, steps: ["1 bridge + 1 knee opening", "Hold hips up + open knees"])
                ],
                intervalCue: "Change every 30s • 1, 2, 3, 2, 1 bridges and knee openings, then hold and open")
    ]

    var isHomeGlute: Bool { !videoSets.isEmpty }

    // If a user adds extra sets, cycle through the original sides or bridge sequence.
    private func videoSet(slot: Int) -> HomeGluteSet? {
        guard slot >= 0, isHomeGlute else { return nil }
        return videoSets[slot % videoSets.count]
    }

    func sideLabel(slot: Int) -> String? { videoSet(slot: slot)?.side }
    func intervalSteps(slot: Int) -> [String] { videoSet(slot: slot)?.steps ?? [] }
    func videoStart(slot: Int) -> Int? { videoSet(slot: slot)?.videoStart }
    var videoStart: Int? { videoStart(slot: 0) }

    func videoURL(slot: Int) -> URL? {
        guard let start = videoStart(slot: slot) else { return nil }
        return URL(string: "\(Self.homeVideoURL.absoluteString)&t=\(start)s")
    }
    var videoURL: URL? { videoURL(slot: 0) }
}

extension GymPlan {
    static func homeGlutes(cardioMinutes: Int? = nil) -> GymPlan {
        let targets = GymMove.homeGlutes.map {
            LiftTarget(id: $0.id, sets: $0.videoSets.count, reps: $0.reps.lowerBound)
        }
        return GymPlan(focus: .glutes, title: "Home glutes", exercises: targets, cardioMinutes: cardioMinutes)
    }

    var isHomeGlutes: Bool {
        Set(GymMove.homeGlutes.map(\.id)).isSubset(of: exercises.map(\.id))
    }

    /// The full video timer only fits the original exercise order and intervals.
    var isOriginalHomeGlutes: Bool {
        guard exercises.count == GymMove.homeGlutes.count else { return false }
        return zip(exercises, GymMove.homeGlutes).allSatisfy { target, move in
            target.id == move.id && target.sets == move.videoSets.count &&
                (target.reps ?? move.reps.lowerBound) == move.reps.lowerBound
        }
    }
}

/// Rest belongs to the preceding set. The three bridge rows run continuously.
struct HomeGluteInterval {
    let move: GymMove
    let slot: Int
    let cue: String
    let seconds: Int
    let isRest: Bool
    let completesSet: Bool
    let startSeconds: Int
    let videoStart: Int

    static let sequence: [HomeGluteInterval] = {
        var result: [HomeGluteInterval] = []
        for (index, move) in GymMove.homeGlutes.enumerated() {
            let duration = move.reps.lowerBound
            for (slot, set) in move.videoSets.enumerated() {
                let seconds = duration / set.steps.count
                // Each on-screen countdown also displays zero for one second.
                var position = set.videoStart
                for (step, cue) in set.steps.enumerated() {
                    result.append(HomeGluteInterval(move: move, slot: slot, cue: cue, seconds: seconds,
                        isRest: false, completesSet: step == set.steps.count - 1,
                        startSeconds: step * seconds, videoStart: position))
                    position += seconds + 1
                }
                let changeSides = set.side == "Right"
                let changeMove = slot == move.videoSets.count - 1 && index < GymMove.homeGlutes.count - 1
                if changeSides || changeMove {
                    result.append(HomeGluteInterval(move: move, slot: slot,
                        cue: changeSides ? "Switch to the left side" : "Rest",
                        seconds: changeSides ? 10 : 20, isRest: true, completesSet: false,
                        startSeconds: duration, videoStart: position))
                }
            }
        }
        return result
    }()
}
