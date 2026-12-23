import SwiftUI

/// The Milky Way core's path over the skyline, as seen from the place. The window is the bright part.
/// The rows below it carry the same facts as text.
struct SkylineChart: View {
    let night: MilkyWay.Night
    /// Without one the horizon is level.
    let profile: HorizonProfile?
    @Environment(SettingsStore.self) private var settings
    @Environment(LocationStore.self) private var location
    @ScaledMetric(relativeTo: .caption2) private var labelSize: CGFloat = 11

    private struct Track {
        /// Azimuths run on past 0° and 360°, so that the path never jumps across the chart.
        var points: [(time: Date, azimuth: Double, altitude: Double)] = []

        init(_ samples: [MilkyWay.Sample]) {
            for sample in samples {
                var azimuth = sample.position.azimuth
                if let last = points.last?.azimuth { azimuth += 360 * ((last - azimuth) / 360).rounded() }
                points.append((sample.time, azimuth, sample.position.altitude))
            }
        }

        func point(at time: Date) -> (azimuth: Double, altitude: Double)? {
            guard let after = points.firstIndex(where: { $0.time >= time }) else { return nil }
            guard after > 0 else { return (points[0].azimuth, points[0].altitude) }
            let a = points[after - 1], b = points[after]
            let share = time.timeIntervalSince(a.time) / b.time.timeIntervalSince(a.time)
            return (a.azimuth + (b.azimuth - a.azimuth) * share, a.altitude + (b.altitude - a.altitude) * share)
        }
    }

    var body: some View {
        Canvas { [labelSize] context, size in
            let track = Track(night.path)
            guard let low = track.points.map(\.azimuth).min(), let high = track.points.map(\.azimuth).max(),
                  let top = track.points.map(\.altitude).max() else { return }
            let span = max(high - low, 60) + 16
            let west = (low + high - span) / 2
            let ground = size.height - labelSize - 8
            let sky: [(azimuth: Double, altitude: Double)] = (0...120).map { step in
                let azimuth = west + span * Double(step) / 120
                return (azimuth, max(0, profile?.skyline(atAzimuth: azimuth) ?? 0))
            }
            let ceiling = max(20, max(top, sky.map(\.altitude).max() ?? 0) * 1.25)
            func place(_ azimuth: Double, _ altitude: Double) -> CGPoint {
                CGPoint(x: (azimuth - west) / span * size.width, y: ground * (1 - altitude / ceiling))
            }
            func label(_ text: String, _ color: Color = Theme.mutedForeground) -> GraphicsContext.ResolvedText {
                context.resolve(Text(text).font(.system(size: labelSize, weight: .medium, design: .rounded)).foregroundStyle(color))
            }

            let spacing = ceiling > 50 ? 30.0 : 10
            for altitude in stride(from: spacing, to: ceiling, by: spacing) {
                let y = place(west, altitude).y
                context.stroke(Path { $0.move(to: CGPoint(x: 0, y: y)); $0.addLine(to: CGPoint(x: size.width, y: y)) },
                               with: .color(Theme.hairline), lineWidth: 0.6)
                context.draw(label("\(Int(altitude))°"), at: CGPoint(x: 0, y: y - 1), anchor: .bottomLeading)
            }

            func line(_ points: [(azimuth: Double, altitude: Double)]) -> Path {
                Path { $0.addLines(points.map { place($0.azimuth, $0.altitude) }) }
            }
            context.stroke(line(track.points.map { ($0.azimuth, $0.altitude) }), with: .color(.white.opacity(0.28)),
                           style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [2, 5]))
            if let window = night.window, let start = track.point(at: window.start), let end = track.point(at: window.end) {
                let inside = track.points.filter { window.contains($0.time) }.map { ($0.azimuth, $0.altitude) }
                let bright = line([start] + inside + [end])
                context.stroke(bright, with: .color(Theme.moonAccent.opacity(0.22)), style: StrokeStyle(lineWidth: 11, lineCap: .round))
                context.stroke(bright, with: .color(Theme.moonAccent), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
            }

            // The terrain covers whatever the core does behind it.
            var terrain = line(sky)
            context.stroke(terrain, with: .color(Theme.primary.opacity(0.7)), lineWidth: 1)
            terrain.addLine(to: CGPoint(x: size.width, y: ground))
            terrain.addLine(to: CGPoint(x: 0, y: ground))
            terrain.closeSubpath()
            context.fill(terrain, with: .linearGradient(
                Gradient(colors: [Theme.secondary, Theme.card]), startPoint: CGPoint(x: 0, y: ground * 0.4), endPoint: CGPoint(x: 0, y: ground)
            ))
            context.stroke(Path { $0.move(to: CGPoint(x: 0, y: ground)); $0.addLine(to: CGPoint(x: size.width, y: ground)) },
                           with: .color(Theme.hairline), lineWidth: 1)

            for azimuth in stride(from: (west / 45).rounded(.up) * 45, through: west + span, by: 45) {
                let name = label(Formatting.formatAzimuthDirection(azimuth), Theme.primary)
                let half = name.measure(in: size).width / 2
                let x = min(size.width - half, max(half, place(azimuth, 0).x))
                context.draw(name, at: CGPoint(x: x, y: size.height), anchor: .bottom)
            }

            if let window = night.window {
                for time in [window.start, window.end] {
                    guard let point = track.point(at: time) else { continue }
                    let center = place(point.azimuth, point.altitude)
                    let dot = Path(ellipseIn: CGRect(x: center.x - 4, y: center.y - 4, width: 8, height: 8))
                    context.fill(dot, with: .color(Theme.foreground))
                    let name = label(Formatting.formatTime(time, format: settings.timeFormat, timeZone: location.timeZone), Theme.foreground)
                    // Beside the path: above it on its outer side, or below it at the edge of the chart.
                    let before = track.point(at: time.addingTimeInterval(-300)) ?? point
                    let after = track.point(at: time.addingTimeInterval(300)) ?? point
                    let climbs = (after.altitude - before.altitude) * (after.azimuth - before.azimuth) > 0
                    let width = name.measure(in: size).width + 6
                    let y = max(labelSize + 2, center.y - 5)
                    if climbs {
                        let fits = center.x >= width
                        context.draw(name, at: CGPoint(x: center.x + (fits ? -6 : 10), y: fits ? y : center.y), anchor: fits ? .bottomTrailing : .topLeading)
                    } else {
                        let fits = center.x + width <= size.width
                        context.draw(name, at: CGPoint(x: center.x + (fits ? 6 : -10), y: fits ? y : center.y), anchor: fits ? .bottomLeading : .topTrailing)
                    }
                }
            }
        }
        .frame(height: 172)
        .accessibilityHidden(true)
    }
}
