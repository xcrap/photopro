import Foundation
import Testing
@testable import PhotoPro

struct AlertTimeTests {
    @Test(arguments: [0, 1])
    func nightAlertDistinguishesBothOccurrencesOfTheRepeatedHour(clearHour: Int) throws {
        let now = try #require(ISODate.parse("2026-10-31T16:00:00Z"))
        let first = try #require(ISODate.parse("2026-11-01T05:00:00Z"))
        let hours = [first, first.addingTimeInterval(3600)]
        let clouds = hours.indices.map { $0 == clearHour ? 0 : 100 }
        let forecast = WeatherForecast(
            latitude: 40.713, longitude: -74.006, timezone: "America/New_York",
            hourly: .init(time: hours.map(\.timeIntervalSince1970), windSpeed10m: [5, 5],
                          cloudCover: clouds, cloudCoverLow: clouds, cloudCoverMid: [0, 0],
                          cloudCoverHigh: [0, 0], relativeHumidity2m: [60, 60]),
            fetchedAt: now.timeIntervalSince1970
        )
        let place = AlertPlace(name: "New York", latitude: forecast.latitude, longitude: forecast.longitude,
                               timeZoneIdentifier: forecast.timezone, forecast: forecast)
        var rules = ScoringRules.standard
        rules.nightHours = 1
        rules.night = rules.night.setting(.clearSky, to: 100)
        rules.night.limitMoon = false
        let alerts = AlertPlanner.goodLight(places: [place], minimumScore: 90, format: .twentyFourHour, now: now, rules: rules)
        let alert = try #require(alerts.first)
        let offset = clearHour == 0 ? "UTC−4" : "UTC−5"
        #expect(alert.id == "goodLight-2026-10-31")
        #expect(alert.target.page == .moon)
        #expect(alert.target.time == hours[clearHour])
        #expect(alert.body.hasPrefix("Best from 01:00 \(offset) in New York."))
    }
}
