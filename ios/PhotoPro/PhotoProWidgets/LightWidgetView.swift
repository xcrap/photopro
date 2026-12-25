import SwiftUI
import WidgetKit

struct LightWidgetView: View {
    let snapshot: LightSnapshot?
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if let snapshot {
            switch family {
            case .systemMedium: MediumLight(snapshot: snapshot)
            case .accessoryRectangular: GoldenHourCountdown(snapshot: snapshot)
            case .accessoryCircular: ScoreGauge(snapshot: snapshot)
            default: SmallLight(snapshot: snapshot)
            }
        } else if family == .accessoryCircular {
            Image(systemName: "sun.horizon").font(.title2).accessibilityLabel("Open PhotoPro once")
        } else {
            Text("Open PhotoPro once to set this up.")
                .font(.footnote)
                .foregroundStyle(Theme.mutedForeground)
        }
    }
}

extension LightSnapshot {
    func time(_ date: Date) -> String {
        Formatting.formatTime(date, format: place.timeFormat, timeZone: zone)
    }

    /// Instead of the changes of light, when there are none.
    var emptyMessage: String { polarMessage ?? "No change of light today" }
}

/// Counts down by itself: iOS keeps it running between two drawings of the widget.
private struct Countdown: View {
    let snapshot: LightSnapshot
    let end: Date
    var alignment = TextAlignment.leading

    var body: some View {
        Text(timerInterval: min(snapshot.date, end)...end, countsDown: true)
            .monospacedDigit()
            // It takes all the width it gets, so the alignment places the digits.
            .multilineTextAlignment(alignment)
    }
}

private struct PlaceName: View {
    let snapshot: LightSnapshot

    var body: some View {
        Text(snapshot.place.name)
            .privacySensitive()
            .font(.caption2)
            .foregroundStyle(Theme.mutedForeground)
            .lineLimit(1)
    }
}

private struct Score: View {
    let label: String
    let score: Int?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.spacingXS) {
            Text(label).font(.caption).foregroundStyle(Theme.mutedForeground)
            Text(score.map(String.init) ?? "–")
                .font(.system(.callout, design: .rounded, weight: .semibold).monospacedDigit())
                .foregroundStyle(score.map(Theme.scoreColor) ?? Theme.mutedForeground)
                .widgetAccentable()
        }
        .lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(score.map { "\(label) score \($0), \(Theme.scoreLabel(for: $0))" } ?? "\(label) score not available")
    }
}

// MARK: - Home Screen

private struct SmallLight: View {
    let snapshot: LightSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PlaceName(snapshot: snapshot)
            Spacer(minLength: Theme.spacingXS)
            if let next = snapshot.events.first {
                Label(next.title, systemImage: next.symbol)
                    .labelStyle(.titleAndIcon)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(next.accent)
                    .widgetAccentable()
                Countdown(snapshot: snapshot, end: next.time)
                    .font(.system(.title, design: .rounded, weight: .semibold))
                    .foregroundStyle(Theme.foreground)
                Text("at \(snapshot.time(next.time))")
                    .font(.caption)
                    .foregroundStyle(Theme.mutedForeground)
            } else {
                Text(snapshot.emptyMessage).font(.subheadline).foregroundStyle(Theme.foreground)
            }
            Spacer(minLength: Theme.spacingXS)
            Score(label: snapshot.best?.profile.label ?? "Today", score: snapshot.best?.score)
        }
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

private struct MediumLight: View {
    let snapshot: LightSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                PlaceName(snapshot: snapshot)
                Spacer(minLength: Theme.spacingSM)
                if let next = snapshot.events.first {
                    Countdown(snapshot: snapshot, end: next.time, alignment: .trailing)
                        .font(.system(.caption, design: .rounded, weight: .medium))
                        .foregroundStyle(next.accent)
                        .frame(maxWidth: 80, alignment: .trailing)
                }
            }
            Spacer(minLength: Theme.spacingSM)
            if snapshot.events.isEmpty {
                Text(snapshot.emptyMessage).font(.subheadline).foregroundStyle(Theme.foreground)
            } else {
                HStack(alignment: .top, spacing: Theme.spacingSM) {
                    ForEach(snapshot.events, id: \.time) { column($0) }
                }
            }
            Spacer(minLength: Theme.spacingSM)
            HStack(spacing: Theme.spacingLG) {
                Score(label: "Sunset", score: snapshot.sunset)
                Score(label: "Night", score: snapshot.night)
                Score(label: "Sunrise", score: snapshot.sunrise)
            }
        }
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func column(_ event: LightEvent) -> some View {
        VStack(spacing: 3) {
            Image(systemName: event.symbol)
                .font(.body)
                .foregroundStyle(event.accent)
                .frame(height: 20)
                .widgetAccentable()
                .accessibilityHidden(true)
            Text(snapshot.time(event.time))
                .font(.system(.footnote, design: .rounded, weight: .semibold).monospacedDigit())
                .foregroundStyle(Theme.foreground)
            Text(event.title)
                .font(.caption2)
                .foregroundStyle(Theme.mutedForeground)
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Lock Screen

private struct GoldenHourCountdown: View {
    let snapshot: LightSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let golden = snapshot.golden {
                let isNow = golden.start <= snapshot.date
                Label(isNow ? "Golden hour now" : "Golden hour", systemImage: "sun.horizon.fill")
                    .font(.subheadline.weight(.semibold))
                    .widgetAccentable()
                Countdown(snapshot: snapshot, end: isNow ? golden.end : golden.start)
                    .font(.system(.headline, design: .rounded, weight: .semibold))
                Text(isNow ? "until \(snapshot.time(golden.end))" : "at \(snapshot.time(golden.start))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text(snapshot.isGoldenAllDay ? "Golden hour all day" : "No golden hour").font(.subheadline.weight(.semibold))
                Text(snapshot.emptyMessage).font(.caption).foregroundStyle(.secondary)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct ScoreGauge: View {
    let snapshot: LightSnapshot

    var body: some View {
        let best = snapshot.best
        Gauge(value: Double(best?.score ?? 0), in: 0...100) {
            Image(systemName: (best?.profile ?? .sunset).symbol)
        } currentValueLabel: {
            Text(best.map { String($0.score) } ?? "–")
        }
        .gaugeStyle(.accessoryCircular)
        .widgetAccentable()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(best.map { "\($0.profile.label) score \($0.score)" } ?? "Score not available")
    }
}
