import XCTest

/// The only test that needs the network. It is skipped when Open-Meteo cannot be reached.
@MainActor
final class LiveForecastTests: XCTestCase {
    func testForecastLoadsFromOpenMeteo() async throws {
        let url = URL(string: "https://api.open-meteo.com/v1/forecast?latitude=40.71&longitude=-74.01&hourly=cloud_cover&forecast_days=1")!
        let response = try? await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 10)).1
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw XCTSkip("Open-Meteo cannot be reached")
        }

        let app = launchApp("-liveForecast")
        XCTAssertTrue(app.buttons["homeForecast.sunset"].waitForExistence(timeout: 30))
        app.buttons["Week"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Week"].waitForExistence(timeout: 5))
        let updated = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Updated '")).firstMatch
        XCTAssertTrue(updated.waitForExistence(timeout: 5))
    }
}
