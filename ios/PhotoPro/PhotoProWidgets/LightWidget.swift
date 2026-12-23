import SwiftUI
import WidgetKit

@main
struct PhotoProWidgets: WidgetBundle {
    var body: some Widget {
        LightWidget()
        GoldenHourActivity()
    }
}

struct LightWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetData.widgetKind, provider: LightProvider()) { entry in
            LightWidgetView(snapshot: entry.snapshot)
                .containerBackground(Theme.background, for: .widget)
                .environment(\.colorScheme, .dark)
        }
        .configurationDisplayName("Light")
        .description("The next change of light, and how today scores.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryCircular])
    }
}

struct LightEntry: TimelineEntry {
    let date: Date
    /// `nil` until the app has been opened once and handed over its place.
    let snapshot: LightSnapshot?
}

struct LightProvider: TimelineProvider {
    /// After a forecast that could not be loaded. iOS allows a widget a few dozen updates a day.
    private static let retryDelay: TimeInterval = 3600

    func placeholder(in context: Context) -> LightEntry {
        LightEntry(date: .now, snapshot: .sample(at: .now))
    }

    func getSnapshot(in context: Context, completion: @escaping (LightEntry) -> Void) {
        let now = Date.now
        guard let data = WidgetData.shared, let place = data.place else {
            return completion(LightEntry(date: now, snapshot: context.isPreview ? .sample(at: now) : nil))
        }
        completion(LightEntry(date: now, snapshot: LightSnapshot(place: place, forecast: data.forecast(for: place), at: now)))
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<LightEntry>) -> Void) {
        Task { completion(await timeline(at: .now)) }
    }

    private func timeline(at now: Date) async -> Timeline<LightEntry> {
        guard let data = WidgetData.shared, let place = data.place else {
            return Timeline(entries: [LightEntry(date: now, snapshot: nil)], policy: .never)
        }
        var forecast = data.forecast(for: place)
        if forecast?.isWithin(WeatherForecast.refreshAge, at: now) != true,
           let newer = try? await WeatherService.fetchForecast(latitude: place.latitude, longitude: place.longitude) {
            forecast = newer
            // The app may have moved on to another place while this loaded.
            if data.place == place { data.save(newer) }
        }
        let entries = LightSnapshot.instants(place: place, forecast: forecast, from: now).map {
            LightEntry(date: $0, snapshot: LightSnapshot(place: place, forecast: forecast, at: $0))
        }
        let expiry = forecast.map { Date(timeIntervalSince1970: $0.fetchedAt + WeatherForecast.refreshAge) } ?? now
        return Timeline(entries: entries, policy: .after(max(expiry, now.addingTimeInterval(Self.retryDelay))))
    }
}
