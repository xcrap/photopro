import SwiftUI

/// The answer first: is the coming light worth going out for, why, and when is it better?
struct Verdict: View {
    let choices: [ShootingForecast.Choice]
    @Environment(WeatherStore.self) private var weather
    @Environment(PlanningStore.self) private var plan
    @Environment(LocationStore.self) private var location
    @Environment(SettingsStore.self) private var settings

    var body: some View {
        let zone = location.timeZone
        if let best = Self.best(of: choices) {
            VStack(alignment: .leading, spacing: Theme.spacingMD) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(Self.headline(choices, live: plan.isLive, now: plan.now, zone: zone))
                        .font(.title3.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                    Text(Self.reason(choices, live: plan.isLive, now: plan.now, zone: zone)?.window.conditions.summary ?? "")
                        .font(.subheadline)
                        .foregroundStyle(Theme.primary)
                }
                .fixedSize(horizontal: false, vertical: true)
                if let better = Self.better(than: best, in: weather.dailyScores) {
                    link(to: better, zone: zone)
                }
            }
            .padding(.vertical, Theme.spacingMD)
            .observatoryPanel(inset: Theme.spacingLG)
        }
    }

    private func link(to day: DailyPhotoScore, zone: TimeZone) -> some View {
        let color = Theme.scoreColor(for: day.score)
        return NavigationLink(value: WeekDetail(coordinateKey: location.coordinateKey, dayID: day.id, profile: day.bestProfile)) {
            HStack(spacing: Theme.spacingMD) {
                ScoreRing(score: day.score, size: 40)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Better: \(Self.moment(of: day, in: weather.dailyScores, now: plan.now, zone: zone))")
                        .font(.subheadline.weight(.semibold))
                    Text(Formatting.formatDateTime(day.bestTime, format: settings.timeFormat, timeZone: zone))
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(Theme.mutedForeground)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.mutedForeground)
                    .accessibilityHidden(true)
            }
            .padding(Theme.spacingSM + 2)
            .background(color.opacity(0.10), in: RoundedRectangle(cornerRadius: Theme.radiusLG, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Shows conditions and map planning")
        .accessibilityIdentifier("homeBetter")
    }

    // MARK: - Wording (ALGORITHM.md → "The verdict on Home")

    /// The highest score, and the earliest of equals.
    static func best(of choices: [ShootingForecast.Choice]) -> ShootingForecast.Choice? {
        choices.max { $0.window.score < $1.window.score }
    }

    /// The best of the week, when it is at least 10 points higher.
    static func better(than choice: ShootingForecast.Choice, in days: [DailyPhotoScore]) -> DailyPhotoScore? {
        guard let top = days.max(by: { $0.score < $1.score }), top.score >= choice.window.score + 10 else { return nil }
        return top
    }

    static func headline(_ choices: [ShootingForecast.Choice], live: Bool, now: Date, zone: TimeZone) -> String {
        guard let best = best(of: choices) else { return "" }
        let rating = Theme.scoreLabel(for: best.window.score)
        let isNight = best.window.profile == .night
        if best.window.score >= 50 {
            // A custom preset can give full points for calm wind under a completely overcast sky.
            let subject = best.window.conditions.customRule != nil ? "score" : (isNight ? "sky" : "light")
            guard live else { return isNight ? "\(rating) \(subject) that night" : "\(rating) \(subject) at \(best.window.profile.rawValue)" }
            let moment = moment(best.window.profile, on: isNight ? best.day.displayDate : best.window.bestTime, now: now, zone: zone)
            return isNight ? "\(rating) \(subject) \(moment)" : "\(rating) \(subject) for \(moment)"
        }
        let custom = choices.contains { $0.window.conditions.customRule != nil }
        let poor = custom ? "Poor score" : "Poor light"
        guard live else { return "\(poor) on this day" }
        // The days ahead that have a sunrise or sunset. In a polar night the next one can be weeks away.
        let sunDays = choices.filter(\.window.profile.isSunEvent).map { AstroDateHelper.dayDifference(from: now, to: $0.window.bestTime, in: zone) }
        if sunDays.contains(0) { return "\(poor) today" }
        let hasNight = choices.contains { $0.window.profile == .night }
        if sunDays.contains(1) { return hasNight ? "\(poor) tonight and tomorrow" : "\(poor) tomorrow" }
        if hasNight { return custom ? "Poor score tonight" : "Poor sky tonight" }
        return "\(poor) in the next days"
    }

    /// The score whose summary explains the headline: the highest one that the headline is about.
    static func reason(_ choices: [ShootingForecast.Choice], live: Bool, now: Date, zone: TimeZone) -> ShootingForecast.Choice? {
        guard let best = best(of: choices), live, best.window.score < 50 else { return best(of: choices) }
        let today = choices.filter {
            $0.window.profile.isSunEvent && AstroDateHelper.dayDifference(from: now, to: $0.window.bestTime, in: zone) == 0
        }
        return self.best(of: today) ?? best
    }

    /// The best moment of one of `days`. While last evening's night still runs, it is the one called
    /// tonight, and the coming one goes by its weekday.
    static func moment(of day: DailyPhotoScore, in days: [DailyPhotoScore], now: Date, zone: TimeZone) -> String {
        func offset(_ day: DailyPhotoScore) -> Int { AstroDateHelper.dayDifference(from: now, to: day.displayDate, in: zone) }
        if day.bestProfile == .night, offset(day) == 0, days.contains(where: { offset($0) == -1 }) {
            return "\(Formatting.string(from: day.displayDate, pattern: "EEEE", timeZone: zone)) night"
        }
        return moment(day.bestProfile, on: day.bestProfile == .night ? day.displayDate : day.bestTime, now: now, zone: zone)
    }

    /// "today's sunset", "tomorrow's sunrise", "Friday's sunset", "tonight" or "Friday night". A night
    /// goes by the date on which it starts, so it is still tonight after midnight. A sunrise or sunset
    /// goes by its own date: far north in June the sunset of a day can come after midnight.
    static func moment(_ profile: WeatherProfile, on day: Date, now: Date, zone: TimeZone) -> String {
        let weekday = Formatting.string(from: day, pattern: "EEEE", timeZone: zone)
        let offset = AstroDateHelper.dayDifference(from: now, to: day, in: zone)
        guard profile == .night else {
            return "\(offset == 0 ? "today" : offset == 1 ? "tomorrow" : weekday)'s \(profile.rawValue)"
        }
        return offset == 0 || offset == -1 ? "tonight" : offset == 1 ? "tomorrow night" : "\(weekday) night"
    }
}
