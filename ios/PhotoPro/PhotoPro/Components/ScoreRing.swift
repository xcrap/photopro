import SwiftUI

/// A score as an arc in the color of its rating.
struct ScoreRing: View {
    let score: Int
    var size: CGFloat = 52
    @ScaledMetric(relativeTo: .title3) private var scale: CGFloat = 1

    var body: some View {
        let color = Theme.scoreColor(for: score)
        let diameter = size * min(max(scale, 1), 1.5)
        let width = diameter * 0.09
        ZStack {
            Circle().inset(by: width / 2).stroke(color.opacity(0.2), lineWidth: width)
            Circle().inset(by: width / 2).trim(from: 0, to: Double(score) / 100)
                .stroke(color, style: StrokeStyle(lineWidth: width, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .opacity(score > 0 ? 1 : 0)
            Text("\(score)")
                .font(.system(size: diameter * 0.36, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.foreground)
        }
        .frame(width: diameter, height: diameter)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(score) out of 100, \(Theme.scoreLabel(for: score))")
    }
}
