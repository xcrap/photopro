import SwiftUI

/// Event cards can be far from the forecast page or list header that shows the data's age.
struct EventWeatherBadge: View {
    let conditions: ScoredConditions

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            WeatherBadge(conditions: conditions, showRating: true)
            ForecastWarning()
        }
    }
}

/// A compact score with a full touch target and an accessible breakdown.
struct WeatherBadge: View {
    let conditions: ScoredConditions
    var compact = false
    var showRating = false

    @State private var showingBreakdown = false
    @Environment(\.dynamicTypeSize) private var typeSize

    private var score: Int { conditions.score }
    private var color: Color { Theme.scoreColor(for: score) }

    var body: some View {
        let layout = showRating && typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.spacingXS))
            : AnyLayout(HStackLayout(spacing: Theme.spacingXS))
        Button {
            showingBreakdown = true
        } label: {
            layout {
                if !compact {
                    HStack(spacing: Theme.spacingXS) {
                        Image(systemName: conditions.profile.symbol)
                        if showRating { Text(conditions.rating) }
                    }
                }
                HStack(spacing: Theme.spacingXS) {
                    Text(showRating ? "\(score)/100" : "\(score)").monospacedDigit()
                    if showRating { Image(systemName: "info.circle") }
                }
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(color)
            .padding(.horizontal, Theme.spacingSM)
            .padding(.vertical, Theme.spacingXS)
            .background(color.opacity(0.13), in: RoundedRectangle(cornerRadius: Theme.radiusMD))
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(conditions.profile.label) weather score, \(score) out of 100, \(conditions.rating)")
        .accessibilityValue(conditions.summary)
        .accessibilityHint("Shows the score breakdown")
        .sheet(isPresented: $showingBreakdown) {
            WeatherScoreBreakdown(conditions: conditions)
        }
    }
}

private struct WeatherScoreBreakdown: View {
    let conditions: ScoredConditions
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.spacingLG) {
                    Text("\(conditions.rating) · \(conditions.score)/100")
                        .font(Theme.titleFont.monospacedDigit())
                        .foregroundStyle(Theme.scoreColor(for: conditions.score))
                        .accessibilityAddTraits(.isHeader)
                    Text(conditions.summary)
                        .font(Theme.bodyFont)
                    ForecastWarning()
                    Text(explanation)
                        .font(.subheadline)
                        .foregroundStyle(Theme.mutedForeground)
                    ForEach(conditions.breakdown, id: \.label) { component in
                        VStack(alignment: .leading, spacing: Theme.spacingSM) {
                            HStack {
                                Text(component.label)
                                if let weight = component.weight {
                                    Text("\(weight)%").foregroundStyle(Theme.mutedForeground).font(.caption)
                                }
                                Spacer(minLength: Theme.spacingSM)
                                Text("\(component.value)").monospacedDigit()
                            }
                            ProgressView(value: Double(component.value), total: 100)
                                .tint(Theme.scoreColor(for: component.value))
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(component.label)
                        .accessibilityValue(component.weight.map { "\(component.value) out of 100, weight \($0) percent" }
                                            ?? "\(component.value) out of 100")
                    }
                    ForecastCredit()
                }
                .padding(Theme.spacingXL)
            }
            .background(Theme.background)
            .navigationTitle("\(conditions.profile.label) score")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
        .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private var explanation: String {
        if let rule = conditions.customRule {
            var text = "Percentages show your preset’s weights. Each factor is rated out of 100."
            if !conditions.profile.isSunEvent && (rule.limitClouds || (conditions.profile == .night && rule.limitMoon)) {
                text += " The sky limit caps the weighted score."
            }
            if rule.rainPenalty > 0 { text += " Rain reduces it by \(rule.rainPenalty)% per mm, up to 2.5 mm." }
            return text
        }
        switch conditions.profile {
        case .sunrise, .sunset: return "\(conditions.profile.label) scores favor a sky free of lower clouds, with some high cloud to catch the color. Wind counts a little. Rain or snow reduces the whole score."
        case .night: return "Night scores favor clear skies, light wind, low humidity and little light from a Moon above the horizon. Clouds limit the whole score, and rain or snow reduces it."
        case .clearSky: return "Clear-sky scores favor no cloud in any layer, light wind and low humidity. The Moon's brightness does not count. Clouds limit the whole score, and rain or snow reduces it."
        }
    }
}

#Preview {
    let weather = HourlyWeather(time: Date(), windSpeed: 6, cloudCover: 20, cloudCoverLow: 10,
                                cloudCoverMid: 5, cloudCoverHigh: 50, humidity: 70)
    HStack {
        WeatherBadge(conditions: WeatherScoring.scoreWeatherConditions(profile: .sunset, weather: weather))
        WeatherBadge(conditions: WeatherScoring.scoreWeatherConditions(profile: .night, weather: weather), compact: true)
    }
    .padding()
    .background(Theme.background)
    .environment(WeatherStore())
    .environment(SettingsStore())
    .environment(LocationStore(usesGPS: false, reverseGeocode: { _, _ in nil }))
}
