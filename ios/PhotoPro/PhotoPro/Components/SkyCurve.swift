import SwiftUI

extension DayLight {
    var color: Color {
        switch self {
        case .day: Color(red: 0.49, green: 0.67, blue: 0.86)
        case .golden: Theme.sunAccent
        case .blue: Color(red: 0.36, green: 0.50, blue: 1.0)
        case .twilight: Color(red: 0.23, green: 0.28, blue: 0.52)
        case .night: Color(red: 0.12, green: 0.14, blue: 0.27)
        }
    }
}

/// The path of the Sun through a day in the colors of its light, with the Moon as a dashed line.
/// Only a picture: the times beside it carry the facts.
struct SkyCurve: View {
    struct Highlight {
        let time: Date
        let isMoon: Bool
        let accent: Color
    }

    let sky: DaySky
    /// The present, on a live day.
    let now: Date?
    /// The event named beside the curve.
    let highlight: Highlight?
    @ScaledMetric(relativeTo: .caption2) private var labelSize: CGFloat = 11

    var body: some View {
        Canvas { [labelSize] context, size in
            let top = labelSize + 8
            let horizon = size.height * 0.68
            let altitudes = sky.samples.map(\.sun)
            // Low Suns keep a flat curve and polar nights stay below the line.
            let peak = max(altitudes.max() ?? 0, 12)
            let moonPeak = max(sky.samples.map(\.moon).max() ?? 0, peak)
            let depth = max(30, -(altitudes.min() ?? 0))
            func point(_ time: Date, _ altitude: Double, peak: Double) -> CGPoint {
                let y = altitude >= 0 ? horizon - altitude / peak * (horizon - top) : horizon - altitude / depth * (size.height - horizon - 16)
                return CGPoint(x: sky.share(time) * size.width, y: y)
            }
            func altitude(_ body: KeyPath<DaySky.Sample, Double> = \.sun, at time: Date) -> Double {
                guard let after = sky.samples.firstIndex(where: { $0.time >= time }) else { return sky.samples.last?[keyPath: body] ?? 0 }
                guard after > 0 else { return sky.samples[0][keyPath: body] }
                let a = sky.samples[after - 1], b = sky.samples[after]
                let share = time.timeIntervalSince(a.time) / b.time.timeIntervalSince(a.time)
                return a[keyPath: body] + (b[keyPath: body] - a[keyPath: body]) * share
            }

            for band in sky.bands {
                let inside = sky.samples.filter { $0.time > band.start && $0.time < band.end }.map { ($0.time, $0.sun) }
                let points = ([(band.start, altitude(at: band.start))] + inside + [(band.end, altitude(at: band.end))])
                    .map { point($0.0, $0.1, peak: peak) }

                // The light under the curve, above the horizon only.
                var area = Path()
                area.move(to: CGPoint(x: points[0].x, y: horizon))
                for point in points { area.addLine(to: CGPoint(x: point.x, y: min(point.y, horizon))) }
                area.addLine(to: CGPoint(x: points[points.count - 1].x, y: horizon))
                area.closeSubpath()
                context.fill(area, with: .linearGradient(
                    Gradient(colors: [band.light.color.opacity(0.34), band.light.color.opacity(0.05)]),
                    startPoint: CGPoint(x: 0, y: top), endPoint: CGPoint(x: 0, y: horizon)
                ))
            }

            for interval in sky.moonUp {
                let inside = sky.samples.filter { interval.contains($0.time) }.map { point($0.time, max(0, $0.moon), peak: moonPeak) }
                context.stroke(Path { $0.addLines(inside) }, with: .color(Theme.moonAccent.opacity(0.6)),
                               style: StrokeStyle(lineWidth: 1.4, lineCap: .round, dash: [2, 5]))
            }

            context.stroke(Path { $0.move(to: CGPoint(x: 0, y: horizon)); $0.addLine(to: CGPoint(x: size.width, y: horizon)) },
                           with: .color(.white.opacity(0.22)), lineWidth: 0.8)

            for band in sky.bands {
                // What is over fades.
                let present = min(max(now ?? sky.start, band.start), band.end)
                for (start, end, opacity) in [(band.start, present, 0.45), (present, band.end, 1)] where start < end {
                    let inside = sky.samples.filter { $0.time > start && $0.time < end }.map { ($0.time, $0.sun) }
                    let line = Path { $0.addLines(([(start, altitude(at: start))] + inside + [(end, altitude(at: end))]).map { point($0.0, $0.1, peak: peak) }) }
                    context.stroke(line, with: .color(band.light.color.opacity(opacity)),
                                   style: StrokeStyle(lineWidth: band.light == .golden || band.light == .blue ? 4 : 2.4, lineCap: .round, lineJoin: .round))
                }
            }

            if let highlight, sky.contains(highlight.time) {
                let center = point(highlight.time, altitude(highlight.isMoon ? \.moon : \.sun, at: highlight.time),
                                   peak: highlight.isMoon ? moonPeak : peak)
                let ring = Path(ellipseIn: CGRect(x: center.x - 6, y: center.y - 6, width: 12, height: 12))
                context.fill(ring, with: .color(Theme.background))
                context.stroke(ring, with: .color(highlight.accent), lineWidth: 2.4)
            }
            if let now, sky.contains(now) {
                let center = point(now, altitude(at: now), peak: peak)
                let glow = Gradient(colors: [.white.opacity(0.5), .white.opacity(0)])
                context.fill(Path(ellipseIn: CGRect(x: center.x - 16, y: center.y - 16, width: 32, height: 32)),
                             with: .radialGradient(glow, center: center, startRadius: 3, endRadius: 16))
                context.fill(Path(ellipseIn: CGRect(x: center.x - 6, y: center.y - 6, width: 12, height: 12)), with: .color(.white))
                let label = context.resolve(Text("Now").font(.system(size: labelSize, weight: .semibold)).foregroundStyle(Theme.foreground))
                let half = label.measure(in: size).width / 2
                context.draw(label, at: CGPoint(x: min(max(center.x, half), size.width - half), y: center.y - 9), anchor: .bottom)
            }
        }
        .accessibilityHidden(true)
    }
}

/// The light of a stretch of time as one bar.
struct LightBar: View {
    let sky: DaySky
    var height: CGFloat = 8

    var body: some View {
        Canvas { context, size in
            for band in sky.bands {
                let start = sky.share(band.start) * size.width
                // Half a point over the next one hides the seam.
                let width = (sky.share(band.end) - sky.share(band.start)) * size.width + 0.5
                context.fill(Path(CGRect(x: start, y: 0, width: width, height: size.height)), with: .color(band.light.color))
            }
        }
        .frame(height: height)
        .clipShape(Capsule())
        .accessibilityHidden(true)
    }
}
