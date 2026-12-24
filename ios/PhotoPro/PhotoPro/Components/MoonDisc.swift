import SwiftUI

/// The Moon as it hangs in the sky: its seas and brightest craters, the lit part and the lean of both.
struct MoonDisc: View {
    /// 0 to 1 from new moon to new moon.
    let phase: Double
    var size: CGFloat = 200
    /// Degrees clockwise that the lit edge leans.
    var litTilt = 0.0
    /// Degrees clockwise that the Moon's north pole leans.
    var axisTilt = 0.0

    private struct Spot {
        let x: Double, y: Double, width: Double, height: Double, strength: Double
    }

    /// Centres and half widths in Moon radii, north up and east to the right, as seen from Earth.
    private static let seas = [
        Spot(x: -0.32, y: -0.42, width: 0.31, height: 0.27, strength: 0.50), // Imbrium
        Spot(x: 0.20, y: -0.42, width: 0.18, height: 0.16, strength: 0.52),  // Serenitatis
        Spot(x: 0.36, y: -0.12, width: 0.23, height: 0.18, strength: 0.55),  // Tranquillitatis
        Spot(x: 0.71, y: -0.29, width: 0.09, height: 0.12, strength: 0.55),  // Crisium
        Spot(x: 0.62, y: 0.12, width: 0.13, height: 0.20, strength: 0.45),   // Fecunditatis
        Spot(x: 0.43, y: 0.25, width: 0.10, height: 0.10, strength: 0.45),   // Nectaris
        Spot(x: -0.62, y: -0.08, width: 0.24, height: 0.40, strength: 0.46), // Procellarum
        Spot(x: -0.50, y: 0.39, width: 0.11, height: 0.11, strength: 0.48),  // Humorum
        Spot(x: -0.18, y: 0.33, width: 0.22, height: 0.17, strength: 0.40),  // Nubium
        Spot(x: -0.02, y: -0.76, width: 0.40, height: 0.05, strength: 0.36), // Frigoris
        Spot(x: 0.05, y: -0.16, width: 0.10, height: 0.08, strength: 0.34),  // Vaporum
        Spot(x: -0.36, y: 0.12, width: 0.18, height: 0.13, strength: 0.36)   // Cognitum
    ]
    private static let tycho = Spot(x: -0.12, y: 0.70, width: 0.045, height: 0.045, strength: 0.9)
    private static let craters = [
        tycho,
        Spot(x: -0.31, y: -0.15, width: 0.040, height: 0.040, strength: 0.75), // Copernicus
        Spot(x: -0.58, y: -0.12, width: 0.024, height: 0.024, strength: 0.65), // Kepler
        Spot(x: -0.67, y: -0.39, width: 0.024, height: 0.024, strength: 0.85)  // Aristarchus
    ]

    var body: some View {
        // Craters and rays only muddle a small disc.
        let isLarge = size > 60
        Canvas { context, _ in
            let radius = size / 2 - 1
            let center = CGPoint(x: size / 2, y: size / 2)
            let disc = Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
            func place(_ spot: Spot) -> Path {
                Path(ellipseIn: CGRect(x: center.x + (spot.x - spot.width) * radius, y: center.y + (spot.y - spot.height) * radius,
                                       width: spot.width * 2 * radius, height: spot.height * 2 * radius))
            }

            // The dark side by earthshine.
            context.fill(disc, with: .color(Color(red: 0.10, green: 0.115, blue: 0.15)))
            context.drawLayer { lit in
                lit.clip(to: Self.litPath(center: center, radius: radius, phase: phase).applying(Self.turn(litTilt, around: center)))
                lit.fill(disc, with: .radialGradient(
                    Gradient(colors: [Color(red: 0.95, green: 0.94, blue: 0.91), Color(red: 0.86, green: 0.85, blue: 0.82),
                                      Color(red: 0.62, green: 0.61, blue: 0.60)]),
                    center: center, startRadius: radius * 0.1, endRadius: radius * 1.02))
                lit.drawLayer { surface in
                    surface.clip(to: disc)
                    surface.concatenate(Self.turn(axisTilt, around: center))
                    surface.drawLayer { dark in
                        dark.addFilter(.blur(radius: radius * 0.045))
                        for sea in Self.seas {
                            dark.fill(place(sea), with: .color(Color(red: 0.40, green: 0.41, blue: 0.45).opacity(sea.strength)))
                        }
                    }
                    guard isLarge else { return }
                    surface.addFilter(.blur(radius: radius * 0.012))
                    for index in 0..<11 {
                        let angle = Double(index) / 11 * 2 * .pi + 0.3
                        let length = 0.28 + 0.22 * abs(sin(Double(index) * 2.3))
                        let start = CGPoint(x: center.x + Self.tycho.x * radius, y: center.y + Self.tycho.y * radius)
                        let end = CGPoint(x: start.x + cos(angle) * length * radius, y: start.y + sin(angle) * length * radius)
                        surface.stroke(Path { $0.move(to: start); $0.addLine(to: end) }, with: .color(.white.opacity(0.16)), lineWidth: radius * 0.018)
                    }
                    for crater in Self.craters {
                        surface.fill(place(crater), with: .color(.white.opacity(crater.strength * 0.75)))
                    }
                }
            }
            // Keeps a new moon visible.
            context.stroke(disc, with: .color(Theme.moonAccent.opacity(0.16)), lineWidth: 0.75)
        }
        .frame(width: size, height: size)
        .shadow(color: Theme.moonAccent.opacity(isLarge ? 0.35 * Self.litShare(phase) : 0), radius: size * 0.14)
        .accessibilityHidden(true)
    }

    private static func turn(_ degrees: Double, around center: CGPoint) -> CGAffineTransform {
        CGAffineTransform(translationX: center.x, y: center.y).rotated(by: degrees * .pi / 180).translatedBy(x: -center.x, y: -center.y)
    }

    private static func litShare(_ phase: Double) -> Double { (1 - cos(2 * .pi * phase)) / 2 }

    /// Half the limb, on the right while waxing, and the terminator: half an ellipse as wide as the phase makes it.
    nonisolated static func litPath(center: CGPoint, radius: CGFloat, phase: Double) -> Path {
        let side: CGFloat = phase <= 0.5 ? 1 : -1
        // −1 at new moon, 0 at the quarters and 1 at full moon.
        let bulge = -cos(2 * .pi * phase)
        return Path { path in
            path.addArc(center: center, radius: radius, startAngle: .degrees(-90), endAngle: .degrees(90), clockwise: side < 0)
            for step in 0...64 {
                let angle = .pi / 2 - .pi * CGFloat(step) / 64
                path.addLine(to: CGPoint(x: center.x - side * bulge * radius * cos(angle), y: center.y + radius * sin(angle)))
            }
            path.closeSubpath()
        }
    }
}
