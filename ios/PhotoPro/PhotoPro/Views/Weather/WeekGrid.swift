import SwiftUI

/// The best light of the week, then every sunrise, sunset and night in the color of its rating.
struct WeekGrid: View {
    let week: WeekComparison
    @Environment(LocationStore.self) private var location
    @Environment(PlanningStore.self) private var plan
    @Environment(SettingsStore.self) private var settings
    @Environment(\.compactPhone) private var compact
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .subheadline) private var dayWidth: CGFloat = 47

    private var zone: TimeZone { location.timeZone }
    /// Three columns have no room for larger type: each day becomes a list.
    private var isList: Bool { typeSize >= .xxLarge }

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? Theme.spacingSM : Theme.spacingLG) {
            if let best = week.best { hero(best.day) }
            VStack(spacing: isList ? Theme.spacingLG : (compact ? 3 : 6)) {
                if !isList { header }
                ForEach(week.rows) { row in
                    if row.isUncertain, row.id == week.rows.first(where: \.isUncertain)?.id, row.id != week.rows.first?.id {
                        uncertain
                    }
                    if isList { list(row) } else { line(row) }
                }
            }
        }
    }

    private func hero(_ day: DailyPhotoScore) -> some View {
        let color = Theme.scoreColor(for: day.score)
        let moment = Verdict.moment(of: day, in: week.rows.map(\.day), now: plan.now, zone: zone)
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.spacingSM))
            : AnyLayout(HStackLayout(spacing: Theme.spacingLG))
        return NavigationLink(value: target(day, day.bestProfile)) {
            layout {
                ScoreRing(score: day.score, size: compact ? 62 : 74)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Best this week").font(.footnote.weight(.semibold)).foregroundStyle(color)
                    Text(moment.prefix(1).uppercased() + moment.dropFirst()).font(.title3.weight(.semibold))
                    Text(Formatting.formatDateTime(day.bestTime, format: settings.timeFormat, timeZone: zone))
                        .font(.subheadline.monospacedDigit()).foregroundStyle(Theme.primary)
                    // Leave room for all seven rows on short screens. Conditions has the full summary.
                    if !compact || isList {
                        Text(day.conditions.summary).font(.subheadline).foregroundStyle(Theme.mutedForeground)
                    }
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, compact ? Theme.spacingMD : Theme.spacingLG)
            .padding(.vertical, compact ? 6 : Theme.spacingLG)
            .background(color.opacity(0.09), in: RoundedRectangle(cornerRadius: Theme.radiusXL, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Shows conditions and map planning")
        .accessibilityIdentifier("weekBest")
    }

    private var header: some View {
        HStack(spacing: 6) {
            Color.clear.frame(width: dayWidth, height: 1)
            ForEach(WeekComparison.profiles, id: \.self) { profile in
                HStack(spacing: Theme.spacingXS) {
                    Image(systemName: profile.symbol)
                    Text(profile.label)
                }
                .foregroundStyle(Theme.accent(for: profile))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity)
            }
        }
        .font(.footnote.weight(.semibold))
        // Every cell says its profile.
        .accessibilityHidden(true)
    }

    private var uncertain: some View {
        HStack(spacing: Theme.spacingSM) {
            Rectangle().fill(Theme.hairline).frame(height: 0.8)
            Text("Less certain from here").font(.caption).foregroundStyle(Theme.mutedForeground)
                .multilineTextAlignment(.center).layoutPriority(1)
            Rectangle().fill(Theme.hairline).frame(height: 0.8)
        }
        .accessibilityElement(children: .combine)
    }

    private func isToday(_ row: WeekComparison.Row) -> Bool {
        AstroDateHelper.isSameDay(row.day.displayDate, plan.now, in: zone)
    }

    private func line(_ row: WeekComparison.Row) -> some View {
        let selected = row.id == week.selectedID
        return HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 0) {
                Text(isToday(row) ? "Today" : Formatting.string(from: row.day.displayDate, pattern: "EEE", timeZone: zone))
                    .font(.subheadline.weight(.semibold))
                Text(Formatting.formatDateShort(row.day.displayDate, timeZone: zone))
                    .font(.caption).foregroundStyle(Theme.mutedForeground)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(width: dayWidth, alignment: .leading)
            .accessibilityHidden(true)
            ForEach(WeekComparison.profiles, id: \.self) { profile in
                cell(row, profile)
            }
        }
        .background {
            if selected {
                RoundedRectangle(cornerRadius: Theme.radiusMD, style: .continuous)
                    .fill(Theme.primary.opacity(0.16))
                    .padding(-4)
            }
        }
    }

    private func list(_ row: WeekComparison.Row) -> some View {
        VStack(alignment: .leading, spacing: Theme.spacingSM) {
            Text(isToday(row) ? "Today, \(Formatting.formatDateShort(row.day.displayDate, timeZone: zone))"
                 : Formatting.formatWeekdayDate(row.day.displayDate, timeZone: zone))
                .font(.headline)
                .foregroundStyle(row.id == week.selectedID ? Theme.sunAccent : Theme.foreground)
                .accessibilityAddTraits(.isHeader)
            ForEach(WeekComparison.profiles, id: \.self) { profile in
                cell(row, profile)
            }
        }
    }

    @ViewBuilder
    private func cell(_ row: WeekComparison.Row, _ profile: WeatherProfile) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.radiusMD, style: .continuous)
        let height: CGFloat = compact ? 44 : 50
        if let window = row.window(profile) {
            let color = Theme.scoreColor(for: window.score)
            let isBest = row.id == week.best?.id && profile == row.day.bestProfile
            let selected = row.id == week.selectedID
            let clock = Formatting.formatForecastTime(window.bestTime, format: settings.timeFormat, timeZone: zone)
            // The best hour of a night can be on the next date.
            let isOvernight = !AstroDateHelper.isSameDay(row.day.displayDate, window.bestTime, in: zone)
            let time = isOvernight ? "\(Formatting.string(from: window.bestTime, pattern: "EEE", timeZone: zone)) \(clock)" : clock
            let score = Text("\(window.score)")
                .font(.system(isList ? .title3 : .headline, design: .rounded, weight: .semibold))
                .foregroundStyle(window.score >= 50 ? color : Theme.primary)
            NavigationLink(value: target(row.day, profile)) {
                Group {
                    if isList {
                        HStack(spacing: Theme.spacingMD) {
                            VStack(alignment: .leading, spacing: 0) {
                                Text(profile.label).font(.subheadline).foregroundStyle(Theme.accent(for: profile))
                                Text(time).font(.subheadline.monospacedDigit()).foregroundStyle(Theme.primary)
                            }
                            .multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                            score
                        }
                        .padding(.vertical, Theme.spacingSM)
                    } else {
                        VStack(alignment: .leading, spacing: 0) {
                            score
                            Text(time)
                                .font(.caption.monospacedDigit())
                                // Muted text is too faint on the bar of a better score.
                                .foregroundStyle(window.score >= 50 ? Theme.primary : Theme.mutedForeground)
                                .minimumScaleFactor(0.6)
                        }
                        .lineLimit(1)
                    }
                }
                .padding(.horizontal, isList ? Theme.spacingMD : Theme.spacingSM)
                .frame(maxWidth: .infinity, minHeight: height, alignment: .leading)
                .background(alignment: .leading) {
                    GeometryReader { geometry in
                        color.opacity(window.score >= 50 ? 0.28 : 0.13).frame(width: geometry.size.width * Double(window.score) / 100)
                    }
                }
                .background(Theme.card)
                .clipShape(shape)
                .overlay(shape.strokeBorder(isBest ? color : .clear, lineWidth: 1.5))
                .contentShape(shape)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(profile.label), \(Formatting.formatWeekdayDate(window.bestTime, timeZone: zone)) at \(clock)")
            .accessibilityValue("\(window.score) out of 100, \(window.conditions.rating)\(isBest ? ", best of the week" : "")")
            .accessibilityHint("Shows conditions and map planning")
            .accessibilityIdentifier("weekCell.\(profile.rawValue)")
            .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        } else {
            let missing = missing(row, profile)
            Text(isList ? "\(profile.label): \(missing.lowercased())" : missing)
                .font(isList ? .subheadline : .caption)
                .foregroundStyle(Theme.mutedForeground)
                .padding(.horizontal, isList ? Theme.spacingMD : 0)
                .frame(maxWidth: .infinity, minHeight: height, alignment: isList ? .leading : .center)
                .background(Theme.card.opacity(0.5), in: shape)
                .accessibilityLabel("\(profile.label), \(Formatting.formatWeekdayDate(row.day.displayDate, timeZone: zone)): \(missing.lowercased())")
        }
    }

    /// Why there is no score: the sunrise or sunset is behind us, or there is none to score.
    private func missing(_ row: WeekComparison.Row, _ profile: WeatherProfile) -> String {
        let sun = SunCalculator.getSunTimes(date: row.day.displayDate, lat: location.latitude, lon: location.longitude, timeZone: zone)
        let time = profile == .sunrise ? sun.sunrise : profile == .sunset ? sun.sunset : nil
        return time.map { $0 < plan.now } == true ? "Over" : "No score"
    }

    private func target(_ day: DailyPhotoScore, _ profile: WeatherProfile) -> WeekDetail {
        WeekDetail(coordinateKey: location.coordinateKey, dayID: day.id, profile: profile)
    }
}
