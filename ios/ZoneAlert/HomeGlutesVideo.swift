import SwiftUI
import WebKit

/// Only one player can be open on the workout sheet. Remember the start time
/// the user actually chose, even if checking off a set changes the next side.
struct WorkoutClip {
    let key: String
    let start: Int
    let url: URL
}

struct HomeGlutesVideo: View {
    @Binding var playing: WorkoutClip?
    var move: GymMove? = nil
    var slot: Int = 0

    private var clip: WorkoutClip {
        WorkoutClip(key: move?.id ?? GymMove.homeVideoID,
                    start: move?.videoStart(slot: slot) ?? 0,
                    url: move?.videoURL(slot: slot) ?? GymMove.homeVideoURL)
    }
    private var action: String {
        guard let move else { return "Play here" }
        let time = String(format: "%d:%02d", clip.start / 60, clip.start % 60)
        if let side = move.sideLabel(slot: slot) { return "\(side) · \(time)" }
        return "Watch · \(time)"
    }

    var body: some View {
        let active = playing?.key == clip.key
        VStack(alignment: .leading, spacing: 6) {
            if let playing, active {
                YouTubeWorkout(start: playing.start)
                    .frame(maxWidth: .infinity).frame(height: 216)
                    .id(playing.start)
            }
            HStack {
                Button {
                    playing = active ? nil : clip
                } label: {
                    Label(active ? "Close video" : action, systemImage: active ? "xmark.circle" : "play.circle.fill")
                        .font(.subheadline.bold()).frame(minHeight: 44)
                }
                .accessibilityHint(active ? "Stops playback" : "Plays getfitbyivana’s beeps-only workout here")
                Spacer(minLength: 6)
                Link(destination: active ? playing?.url ?? clip.url : clip.url) {
                    Label("Original", systemImage: "arrow.up.right")
                        .font(.footnote.weight(.medium)).frame(minHeight: 44)
                }.foregroundColor(ZA.muted).accessibilityLabel("Open the original on YouTube")
            }.foregroundColor(ZA.lime).buttonStyle(.plain)
            Text("Beeps only here · Original on YouTube").font(.caption).foregroundColor(ZA.muted)
            if let move, move.isHomeGlute, move.sideLabel(slot: slot) == nil, move.videoSets.count > 1 {
                let steps = move.intervalSteps(slot: slot)
                Text("Set \(slot + 1) · " + steps.joined(separator: " → "))
                    .font(.footnote.bold()).foregroundColor(ZA.lilac)
                Text("Run the three minutes back to back in the video.")
                    .font(.footnote).foregroundColor(ZA.muted)
            }
        }
        .onDisappear { if playing?.key == clip.key { playing = nil } }
    }
}

/// A tap creates the official player. There is no web request on the workout
/// sheet until then. The direct YouTube link stays visible if embedding fails.
private struct YouTubeWorkout: UIViewRepresentable {
    let start: Int

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        let web = WKWebView(frame: .zero, configuration: config)
        web.scrollView.isScrollEnabled = false
        web.isOpaque = false
        web.backgroundColor = .black
        // The creator's beeps-only edition has the same 16:16 timeline.
        let source = "https://www.youtube-nocookie.com/embed/voDrD-5N73I?playsinline=1&autoplay=1&start=\(start)"
        if let url = URL(string: source), let appID = Bundle.main.bundleIdentifier {
            var request = URLRequest(url: url)
            request.setValue("https://\(appID.lowercased())", forHTTPHeaderField: "Referer")
            web.load(request)
        }
        return web
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    static func dismantleUIView(_ uiView: WKWebView, coordinator: ()) {
        uiView.pauseAllMediaPlayback(completionHandler: nil)
        uiView.stopLoading()
    }
}
