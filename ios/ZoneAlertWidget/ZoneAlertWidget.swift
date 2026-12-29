import WidgetKit
import SwiftUI
import ActivityKit

@main
struct ZoneAlertWidgetBundle: WidgetBundle {
    var body: some Widget {
        ZoneLiveActivity()
    }
}

/// The actual training-zone color (matches the in-app zone bands).
private func zoneColor(_ zone: Int) -> Color {
    switch zone {
    case 1: return Color(red: 0.95, green: 0.80, blue: 0.25)   // yellow
    case 2: return Color(red: 0.30, green: 0.78, blue: 0.45)   // green
    case 3: return Color(red: 0.62, green: 0.42, blue: 0.94)   // purple
    case 4: return Color(red: 0.98, green: 0.52, blue: 0.29)   // orange
    case 5: return Color(red: 0.98, green: 0.25, blue: 0.27)   // red
    default: return Color(white: 0.6)                          // below Zone 1
    }
}

private func statusText(_ s: String, ceiling: Int, floor: Int) -> String {
    switch s {
    case "low": return "Below target"
    case "high": return "Too high — ease off"
    default: return "In zone (\(floor)–\(ceiling))"
    }
}

struct ZoneLiveActivity: Widget {
    private func missing(_ context: ActivityViewContext<ZoneActivityAttributes>) -> Bool {
        context.isStale || context.state.bpm == 0
    }
    private func shownZone(_ context: ActivityViewContext<ZoneActivityAttributes>) -> Int {
        missing(context) ? 0 : context.state.zone
    }
    private func reading(_ context: ActivityViewContext<ZoneActivityAttributes>) -> String {
        missing(context) ? "—" : String(context.state.bpm)
    }
    private func message(_ context: ActivityViewContext<ZoneActivityAttributes>) -> String {
        missing(context) ? "Waiting for heart rate" : statusText(context.state.status, ceiling: context.state.ceiling, floor: context.state.floor)
    }

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ZoneActivityAttributes.self) { context in
            // Lock Screen / banner
            HStack(spacing: 14) {
                Image(systemName: "heart.fill").foregroundColor(zoneColor(shownZone(context)))
                VStack(alignment: .leading, spacing: 2) {
                    Text(reading(context) + " bpm")
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                    Text(message(context))
                        .font(.caption).foregroundColor(.secondary)
                }
                Spacer()
                Text(shownZone(context) == 0 ? "—" : "Z\(shownZone(context))")
                    .font(.system(size: 28, weight: .heavy))
                    .foregroundColor(zoneColor(shownZone(context)))
            }
            .padding()
            .activityBackgroundTint(Color.black.opacity(0.6))
            .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label(reading(context), systemImage: "heart.fill")
                        .foregroundColor(zoneColor(shownZone(context)))
                        .font(.title3.bold())
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(shownZone(context) == 0 ? "—" : "Zone \(shownZone(context))")
                        .font(.title3.bold())
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text(message(context))
                        .font(.caption).foregroundColor(.secondary)
                }
            } compactLeading: {
                Image(systemName: "heart.fill").foregroundColor(zoneColor(shownZone(context)))
            } compactTrailing: {
                Text(reading(context)).foregroundColor(zoneColor(shownZone(context)))
            } minimal: {
                Text(reading(context)).foregroundColor(zoneColor(shownZone(context)))
            }
        }
    }
}
