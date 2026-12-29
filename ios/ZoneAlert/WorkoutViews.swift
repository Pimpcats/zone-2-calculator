import SwiftUI

// MARK: - Metric cell (Distance / Calories / Pace / Heart rate / Duration)

struct MetricCell: View {
    let icon: String
    let title: String
    let value: String
    let unit: String
    var valueColor: Color = .white

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                Text(title)
            }
            .font(.subheadline)
            .foregroundColor(Color(red: 1.0, green: 0.30, blue: 0.30))

            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value)
                    .font(.system(size: 38, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(valueColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text(unit)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Live HR zone graph (colored bands + real-time HR line)

struct ZoneGraphView: View {
    let history: [Int]
    let mhr: Int
    let bpm: Int?
    private let spacing: CGFloat = 3   // horizontal points per sample

    var body: some View {
        GeometryReader { geo in
            let h = geo.size.height
            let bandH = h / 5
            let contentW = max(geo.size.width, CGFloat(max(history.count, 1)) * spacing)
            HStack(spacing: 4) {
                // Fixed zone-number axis (stays put while the timeline scrolls)
                VStack(spacing: 0) {
                    ForEach(Array((1...5).reversed()), id: \.self) { z in
                        Text("\(z)")
                            .font(.caption2.bold())
                            .foregroundColor(Zones.all[z - 1].color)
                            .frame(width: 14, height: bandH)
                    }
                }
                // Scroll WITHIN here to pan the whole workout; auto-follows the live edge
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        ZStack(alignment: .topLeading) {
                            VStack(spacing: 0) {
                                ForEach(Array((1...5).reversed()), id: \.self) { z in
                                    Zones.all[z - 1].color.opacity(0.85)
                                        .frame(width: contentW, height: bandH)
                                }
                            }
                            hrPath(width: contentW, height: h)
                                .stroke(Color.red, style: StrokeStyle(lineWidth: 2, lineJoin: .round))
                            if let b = bpm, !history.isEmpty {
                                Circle().fill(Color.red).frame(width: 7, height: 7)
                                    .position(x: contentW - 3, y: yFor(b, h))
                            }
                            Color.clear.frame(width: 1, height: h)
                                .position(x: contentW - 0.5, y: h / 2).id("liveEdge")
                        }
                        .frame(width: contentW, height: h)
                    }
                    .onChange(of: history.count) { _ in proxy.scrollTo("liveEdge", anchor: .trailing) }
                    .onAppear { proxy.scrollTo("liveEdge", anchor: .trailing) }
                }
                .clipShape(RoundedRectangle(cornerRadius: 12))
                // Faint bpm range per zone, pinned to the left so it stays put while
                // the timeline scrolls. Recomputes whenever Max HR changes.
                .overlay(alignment: .topLeading) {
                    VStack(spacing: 0) {
                        ForEach(Array((1...5).reversed()), id: \.self) { z in
                            Text(ZoneBarRange.text(z, mhr: mhr))
                                .font(.caption2.bold().monospacedDigit())
                                .foregroundColor(.white.opacity(0.5))
                                .padding(.leading, 6)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .frame(height: bandH)
                        }
                    }
                    .allowsHitTesting(false)
                }
            }
        }
    }

    private func yFor(_ bpm: Int, _ h: CGFloat) -> CGFloat {
        let lo = Double(mhr) * 0.50      // bottom of Zone 1
        let hi = Double(mhr) * 1.00      // top of Zone 5
        let frac = (Double(bpm) - lo) / (hi - lo)
        let clamped = min(max(frac, 0), 1)
        return h - CGFloat(clamped) * h
    }

    private func hrPath(width w: CGFloat, height h: CGFloat) -> Path {
        Path { p in
            guard history.count > 1 else { return }
            let n = history.count
            for (i, bpm) in history.enumerated() {
                let x = w * CGFloat(i) / CGFloat(n - 1)
                let y = yFor(bpm, h)
                if i == 0 { p.move(to: CGPoint(x: x, y: y)) }
                else { p.addLine(to: CGPoint(x: x, y: y)) }
            }
        }
    }
}

// MARK: - Time in zone bars

enum ZoneBarRange {
    /// The classifier uses a strict upper bound. Display each BPM in only one row.
    static func text(_ zone: Int, mhr: Int) -> String {
        let low = Zones.lowerBpm(zone: zone, mhr: mhr)
        if zone == 5 { return "\(low)+" }
        let last = Zones.upperBpm(zone: zone, mhr: mhr) - 1
        return "\(low)–\(last)"
    }
}

struct TimeInZoneView: View {
    let timeInZone: [Double]
    let currentZone: Int
    var mhr: Int? = nil  // Omitted for old logs with unknown historical boundaries.

    var body: some View {
        let longest = max(timeInZone.dropFirst().prefix(5).max() ?? 0, 1)
        VStack(spacing: 6) {
            ForEach(Array(Zones.all.reversed())) { z in
                let seconds = timeInZone.indices.contains(z.id) ? timeInZone[z.id] : 0
                ZoneDurationBar(label: "Z\(z.id)", seconds: seconds, scale: longest, color: z.color,
                                active: currentZone == z.id, range: mhr.map { ZoneBarRange.text(z.id, mhr: $0) })
            }
        }
    }
}

/// A stable, high-contrast time label stays legible even on the yellow Zone 1 bar.
struct ZoneDurationBar: View {
    let label: String
    let seconds: Double
    let scale: Double
    let color: Color
    let active: Bool
    var range: String? = nil
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                                                : AnyLayout(HStackLayout(spacing: 6))
        return layout {
            HStack(spacing: 5) {
                Text(label).font(.subheadline.bold()).foregroundColor(color)
                if let range {
                    Text(range).font(.caption.monospacedDigit()).foregroundColor(active ? .white : ZA.muted)
                }
            }
            .frame(minWidth: range == nil ? 50 : 88, alignment: .leading)
            HStack(spacing: 8) {
                GeometryReader { geo in
                    let share = max(0, min(1, seconds / max(1, scale)))
                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 6).fill(color.opacity(0.22))
                        RoundedRectangle(cornerRadius: 6).fill(color)
                            .frame(width: geo.size.width * CGFloat(share))
                        if active {
                            Image(systemName: "chevron.right.circle.fill").font(.caption.bold())
                                .foregroundColor(.white).background(Circle().fill(ZA.ink))
                                .padding(.leading, 4)
                        }
                    }
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.white, lineWidth: active ? 2 : 0))
                }.frame(height: 25)
                Text(WorkoutViewModel.clock(seconds))
                    .font(.subheadline.weight(active ? .bold : .medium).monospacedDigit())
                    .foregroundColor(active ? .white : ZA.muted)
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label + (range.map { ", \($0) beats per minute" } ?? ""))
        .accessibilityValue((active ? "Current zone, " : "") + WorkoutViewModel.clock(seconds))
    }
}
