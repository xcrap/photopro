import XCTest

@MainActor
final class PlanningFlowTests: XCTestCase {
    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testDatePickerAndLocationControls() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        let date = app.buttons["planningDate"].firstMatch
        XCTAssertTrue(date.waitForExistence(timeout: 12))
        let initialDay = date.label
        date.tap()
        let done = app.buttons["Done"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 4))
        done.tap()
        XCTAssertTrue(date.waitForExistence(timeout: 4))
        XCTAssertEqual(date.label, initialDay)
        app.buttons["locationSettings"].tap()
        XCTAssertTrue(app.textFields["Search places"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.switches["Use GPS"].firstMatch.exists)
        capture("Settings")
    }

    func testObservatoryNavigation() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        let date = app.buttons["planningDate"].firstMatch
        XCTAssertTrue(date.waitForExistence(timeout: 12))
        let initialDay = date.label
        let event = app.buttons["lightEventMap"].firstMatch
        XCTAssertTrue(event.waitForExistence(timeout: 5))
        capture("LiveHome")
        event.tap()
        XCTAssertTrue(app.sliders["mapTimeSlider"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.segmentedControls.buttons["Sun"].isSelected)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(event.waitForExistence(timeout: 5))
        XCTAssertEqual(date.label, initialDay)

        let sunset = app.buttons["homeForecast.sunset"]
        if sunset.exists {
            sunset.tap()
            XCTAssertTrue(app.navigationBars["Conditions"].waitForExistence(timeout: 5))
            capture("Conditions")
            app.navigationBars.buttons.element(boundBy: 0).tap()
        }
        for tab in ["Sun", "Moon", "Night", "Week"] {
            app.buttons[tab].firstMatch.tap()
            XCTAssertTrue(app.navigationBars[tab].waitForExistence(timeout: 5))
            XCTAssertEqual(date.label, initialDay)
            capture("Live" + tab)
        }
        let segment = app.segmentedControls.buttons["Night"]
        if segment.exists {
            segment.tap()
            XCTAssertTrue(segment.isSelected)
            capture("WeekNight")
        }
    }

    func testSharedDayAndEventPreview() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        let date = app.buttons["planningDate"].firstMatch
        XCTAssertTrue(date.waitForExistence(timeout: 12))
        let original = date.label
        app.buttons["Next day"].firstMatch.tap()
        let tomorrow = date.label
        XCTAssertNotEqual(tomorrow, original)
        for tab in ["Sun", "Night", "Week", "Moon"] {
            app.buttons[tab].firstMatch.tap()
            XCTAssertTrue(date.waitForExistence(timeout: 5))
            XCTAssertEqual(date.label, tomorrow)
            capture(tab)
        }
        let opportunities = app.buttons["Opportunities"]
        XCTAssertTrue(opportunities.waitForExistence(timeout: 5))
        opportunities.tap()
        let mapLink = app.buttons["opportunityMap"].firstMatch
        XCTAssertTrue(mapLink.waitForExistence(timeout: 8))
        capture("Opportunity")
        // XCTest scrolls the first result into view on smaller displays.
        if !mapLink.isHittable {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.66))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.40)))
        }
        capture("Alignments")
        mapLink.tap()
        let time = app.sliders["mapTimeSlider"]
        XCTAssertTrue(time.waitForExistence(timeout: 10))
        XCTAssertTrue(app.segmentedControls.buttons["Moon"].isSelected)
        let eventTime = time.value as? String
        XCTAssertNotNil(eventTime)
        let preview = date.label
        capture("Map")
        let next = app.buttons["One minute later"]
        let step = next.isEnabled ? next : app.buttons["One minute earlier"]
        step.tap()
        XCTAssertNotEqual(time.value as? String, eventTime)
        XCTAssertEqual(date.label, preview)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(opportunities.waitForExistence(timeout: 8))
        XCTAssertEqual(date.label, tomorrow)
        app.buttons["Home"].firstMatch.tap()
        XCTAssertEqual(date.label, tomorrow)
        app.buttons["Today"].firstMatch.tap()
        XCTAssertEqual(date.label, original)
        capture("Home")
    }
}
