import SwiftUI

struct WeekDetail: Hashable {
    let coordinateKey: String
    let dayID: String
    let profile: WeatherProfile
}

struct WeatherPage: View {
    @Environment(LocationStore.self) private var location
    @Environment(WeatherStore.self) private var weather
    @Environment(PlanningStore.self) private var plan
    @Environment(\.compactPhone) private var compact
    private var stores = AppStores()

    private var zone: TimeZone { location.timeZone }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                DateNavigator()
                    .padding(.bottom, compact ? 5 : 10)
                ForecastWarning()
                if weather.dailyScores.isEmpty {
                    emptyForecast
                } else {
                    comparison
                }
                if weather.forecast != nil {
                    ForecastFooter()
                }
            }
            .padding(.horizontal, Theme.pageInset)
            .padding(.bottom, Theme.spacingXL)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.always)
        .refreshable { await weather.refresh(at: location) }
        .navigationDestination(for: WeekDetail.self) { target in
            ForecastDetailPage(target: target).environment(stores)
        }
        .observatoryPage("Week")
    }

    @ViewBuilder
    private var comparison: some View {
        let selectedDate = plan.isLive ? nil : plan.date(in: zone)
        let week = WeekComparison(days: weather.dailyScores, selectedDate: selectedDate, now: plan.now, zone: zone)
        if let selectedDate, week.selectedID == nil {
            Text("No remaining forecast windows for \(Formatting.formatDateShort(selectedDate, timeZone: zone)).")
                .font(.subheadline)
                .foregroundStyle(Theme.mutedForeground)
                .padding(.bottom, Theme.spacingSM)
        }
        WeekGrid(week: week)
    }

    @ViewBuilder
    private var emptyForecast: some View {
        if weather.isLoading || weather.forecast == nil && weather.error == nil {
            ProgressView("Loading forecast…")
                .frame(maxWidth: .infinity)
                .padding(.top, Theme.spacingXXL)
        } else if weather.forecast == nil {
            ContentUnavailableView {
                Label("Forecast unavailable", systemImage: "cloud.slash")
            } description: {
                Text(weather.error ?? "Check your connection and try again.")
            } actions: {
                Button("Try again") { Task { await weather.refresh(at: location) } }
            }
        } else {
            ContentUnavailableView(
                "No remaining windows", systemImage: "calendar.badge.clock",
                description: Text("This forecast has no upcoming sunrise, sunset or night hours for this location.")
            )
        }
    }
}

struct ForecastDetailPage: View {
    let target: WeekDetail
    @Environment(SettingsStore.self) private var settings
    private var stores = AppStores()
    @Environment(LocationStore.self) private var location
    @Environment(WeatherStore.self) private var weather

    var body: some View {
        ScrollView {
            if target.coordinateKey == location.coordinateKey,
               let day = weather.dailyScores.first(where: { $0.id == target.dayID }) {
                VStack(spacing: Theme.spacingSM) {
                    ForecastWarning()
                    DayScoreCard(day: day, initialProfile: target.profile)
                    NavigationLink {
                        ScoringPresetsPage().environment(stores)
                    } label: {
                        HStack(spacing: Theme.spacingSM) {
                            Label("Scoring preset", systemImage: "slider.horizontal.3")
                            Spacer()
                            Text(settings.activePreset.name).foregroundStyle(Theme.mutedForeground)
                            Image(systemName: "chevron.right").font(.caption)
                        }
                        .font(.subheadline)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("scoringPresets")
                    ForecastFooter()
                }
                .padding(Theme.pageInset)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            } else {
                ContentUnavailableView(
                    "Forecast has changed", systemImage: "calendar.badge.clock",
                    description: Text("Check Week for the available hours at this location.")
                )
            }
        }
        .refreshable { await weather.refresh(at: location) }
        .background(Theme.background)
        .navigationTitle("Conditions")
        .navigationSubtitle(location.displayName)
        .toolbarTitleDisplayMode(.inline)
    }
}

struct ForecastWarning: View {
    @Environment(WeatherStore.self) private var weather
    @Environment(SettingsStore.self) private var settings
    @Environment(LocationStore.self) private var location

    var body: some View {
        if let message = weather.forecastWarning(format: settings.timeFormat, timeZone: location.timeZone) {
            Label(message, systemImage: "exclamationmark.triangle")
                .font(.subheadline)
                .foregroundStyle(Theme.scoreFair)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, Theme.spacingSM)
        }
    }
}

struct ForecastFooter: View {
    @Environment(WeatherStore.self) private var weather
    @Environment(SettingsStore.self) private var settings
    @Environment(LocationStore.self) private var location
    private var zone: TimeZone { location.timeZone }

    var body: some View {
        HStack(spacing: Theme.spacingSM) {
            VStack(alignment: .leading, spacing: 0) {
                if let date = weather.lastUpdated, weather.error == nil, !weather.isStale {
                    let timestamp = Formatting.formatDateTime(date, format: settings.timeFormat, timeZone: zone)
                    Text("Updated \(timestamp)")
                        .font(.caption)
                        .foregroundStyle(Theme.mutedForeground)
                }
                ForecastCredit()
            }
            Spacer(minLength: 0)
            Button {
                Task { await weather.refresh(at: location) }
            } label: {
                Group {
                    if weather.isLoading {
                        ProgressView()
                    } else {
                        Image(systemName: "arrow.clockwise")
                    }
                }
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
            }
            .disabled(weather.isLoading)
            .accessibilityLabel(weather.isLoading ? "Refreshing forecast" : "Refresh forecast")
        }
        .padding(.top, Theme.spacingLG)
    }
}

/// Open-Meteo's licence asks for a link wherever its data is shown and a note of what was changed.
struct ForecastCredit: View {
    @Environment(SettingsStore.self) private var settings

    var body: some View {
        let preset = settings.activePreset
        let credit = preset.isStandard ? "Scores calculated by PhotoPro." : "PhotoPro scores using “\(preset.name)”."

        Link(destination: URL(string: "https://open-meteo.com/")!) {
            Text("Weather data by \(Text("Open-Meteo.com").underline()). \(credit)")
                .font(.caption2)
                .foregroundStyle(Theme.mutedForeground)
                .multilineTextAlignment(.leading)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
    }
}

extension WeatherStore {
    func refresh(at location: LocationStore) async {
        await fetchForecast(
            latitude: location.latitude, longitude: location.longitude, force: true,
            timeZone: location.timeZoneIdentifier.flatMap(TimeZone.init(identifier:))
        )
    }
}
