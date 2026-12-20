import SwiftUI

/// The arc is a visual scale for the reading. The text always carries the actual value.
struct ObservatoryDial: View {
    let title: String
    let symbol: String
    let value: String
    var suffix = ""
    let detail: String
    let progress: Double
    let accent: Color
    var isScore = false

    @Environment(\.compactPhone) private var compact
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    // From .xxLarge the readout leaves the arc, so inside it these grow by at most about 7%.
    @ScaledMetric(relativeTo: .subheadline) private var textSize: CGFloat = 14
    @ScaledMetric(relativeTo: .largeTitle) private var valueScale: CGFloat = 1

    private var height: CGFloat { isScore ? 158 : 169 }

    var body: some View {
        let arc = Orbit(progress: min(max(progress, 0), 1), accent: accent)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.4), value: progress)
            .accessibilityHidden(true)
        Group {
            if typeSize >= .xxLarge {
                // Keep larger readings out of the tick marks and allow labels to wrap.
                readout
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, Theme.spacingSM)
                    .background(accent.opacity(0.065), in: RoundedRectangle(cornerRadius: Theme.radiusXL))
            } else if compact {
                // A side label leaves room for the full list and 44 pt targets on short phones.
                HStack(spacing: Theme.spacingLG) {
                    ZStack(alignment: .bottom) {
                        arc
                        reading.frame(maxWidth: 105)
                    }
                    .frame(width: 158, height: 83)
                    VStack(alignment: .leading, spacing: Theme.spacingXS) {
                        Label(title, systemImage: symbol)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(accent)
                        Text(detail)
                            .font(.subheadline)
                            .foregroundStyle(Theme.primary)
                    }
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                ZStack(alignment: .bottom) {
                    arc
                    readout
                        .frame(maxWidth: height * 1.31)
                        .padding(.bottom, Theme.spacingXS)
                }
                .frame(height: height)
            }
        }
        .multilineTextAlignment(.center)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var readout: some View {
        let large = typeSize >= .xxLarge
        return VStack(spacing: Theme.spacingXS) {
            Group {
                if large {
                    Label(title, systemImage: symbol)
                } else {
                    // A long name such as "Southern Delta Aquariids" drops the symbol to stay legible.
                    ViewThatFits(in: .horizontal) {
                        Label(title, systemImage: symbol)
                        Text(title)
                    }
                }
            }
            .font(large ? .body.weight(.medium) : .system(size: textSize, weight: .medium))
            .foregroundStyle(accent)
            .lineLimit(large ? nil : 1)
            .minimumScaleFactor(0.78)
            .frame(maxWidth: large ? .infinity : height * 1.05)
            reading
            Text(detail)
                .font(large ? .subheadline : .system(size: textSize))
                .foregroundStyle(Theme.primary)
                .lineLimit(large ? nil : 1)
                .minimumScaleFactor(0.8)
        }
    }

    private var reading: some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(value)
                .font(typeSize >= .xxLarge ? .system(.largeTitle, design: .rounded, weight: .medium)
                      : .system(size: (compact ? 32 : 45) * valueScale, weight: .medium, design: .rounded))
                .tracking(-1.1)
                .foregroundStyle(Theme.foreground)
            if !suffix.isEmpty {
                Text(suffix)
                    .font(.system(.body, design: .rounded, weight: .medium))
                    .foregroundStyle(Theme.mutedForeground)
                    .fixedSize()
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.55)
    }
}

private struct Orbit: View, Animatable {
    nonisolated var progress: Double
    let accent: Color

    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        Canvas { context, size in
            let radius = min((size.width - 48) * 0.43, (size.height - 48) * 0.86)
            let center = CGPoint(x: size.width / 2, y: size.height - 31)
            let bounds = Path(CGRect(origin: .zero, size: size))
            func point(_ fraction: Double, _ offset: CGFloat = 0) -> CGPoint {
                let angle = (1 + fraction) * Double.pi
                return CGPoint(x: center.x + cos(angle) * (radius + offset),
                               y: center.y + sin(angle) * (radius + offset))
            }
            func arc(to fraction: Double, width: CGFloat, color: GraphicsContext.Shading) {
                var curve = Path()
                curve.addArc(center: center, radius: radius, startAngle: .degrees(180),
                             endAngle: .degrees(180 + 180 * fraction), clockwise: false)
                context.stroke(curve, with: color, style: .init(lineWidth: width, lineCap: .round))
            }
            let tip = point(progress)
            let gradient = Gradient(colors: [accent.opacity(0.105), accent.opacity(0.06), accent.opacity(0)])
            let halo = CGPoint(x: center.x, y: center.y - radius * 0.5)
            context.fill(bounds, with: .radialGradient(gradient, center: halo, startRadius: 0, endRadius: radius * 0.52))
            let glow = Gradient(colors: [accent.opacity(0.64), accent.opacity(0.16), accent.opacity(0)])
            context.fill(bounds, with: .radialGradient(glow, center: tip, startRadius: 3, endRadius: 29))
            arc(to: 1, width: 1.6, color: .color(.white.opacity(0.13)))
            if progress > 0 {
                let scale = Gradient(colors: [accent.opacity(0.14), accent.opacity(0.84), accent])
                arc(to: progress, width: 2.1, color: .linearGradient(scale, startPoint: point(0), endPoint: tip))
            }
            for index in 0...80 {
                let fraction = Double(index) / 80
                let major = index.isMultiple(of: 10)
                let even = index.isMultiple(of: 2)
                var tick = Path()
                tick.move(to: point(fraction, -6))
                tick.addLine(to: point(fraction, major ? -19 : (even ? -13 : -10)))
                let alpha = major ? 0.75 : (even ? 0.45 : 0.22)
                let color = fraction < progress ? accent.opacity(alpha) : Color.white.opacity(alpha * 0.55)
                context.stroke(tick, with: .color(color), lineWidth: major ? 1.15 : 0.8)
            }
            let dot = Path(ellipseIn: CGRect(x: tip.x - 6, y: tip.y - 6, width: 12, height: 12))
            context.fill(dot, with: .color(accent))
            context.stroke(dot, with: .color(.white.opacity(0.9)), lineWidth: 1)
        }
        // Reserve room for the glow even at the top and endpoints of the scale.
        .padding(-24)
    }
}
