import XCTest

@MainActor
final class PlanningFlowTests: XCTestCase {
    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// A fresh simulator asks for location access at launch. Declining keeps the stored location
    /// (New York on a fresh install), so the flow does not depend on the simulator's position.
    private func launch() -> XCUIApplication {
        continueAfterFailure = false
        addUIInterruptionMonitor(withDescription: "Location access") { alert in
            for label in ["Don’t Allow", "Don't Allow"] where alert.buttons[label].exists {
                alert.buttons[label].tap()
                return true
            }
            return false
        }
        let app = XCUIApplication()
        app.launch()
        // Resolve the first-run alert before measuring or tapping a row. The
        // location notice inserted on denial moves all the events down one row.
        let alert = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if alert.waitForExistence(timeout: 2) {
            for label in ["Don’t Allow", "Don't Allow"] where alert.buttons[label].exists {
                alert.buttons[label].tap()
                break
            }
        }
        return app
    }

    private func goBack(_ app: XCUIApplication) {
        app.navigationBars.buttons["BackButton"].firstMatch.tap()
    }

    /// The clock at the start of the map slider's spoken value, "16:32 EST" or "4:32 PM EST".
    private func clock(_ slider: XCUIElement) -> String {
        let value = slider.value as? String ?? ""
        return value.split(separator: " ").dropLast().joined(separator: " ")
    }

    /// Waits until one of the elements exists and returns it.
    private func first(of elements: [XCUIElement], timeout: TimeInterval) -> XCUIElement? {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if let found = elements.first(where: \.exists) { return found }
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        } while Date() < deadline
        return nil
    }

    func testDatePickerAndLocationControls() {
        let app = launch()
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

    private func checkVisibleRows(_ app: XCUIApplication, identifier: String, upTo limit: Int) {
        let rows = app.buttons.matching(identifier: identifier)
        let count = min(rows.count, limit)
        XCTAssertGreaterThan(count, 0)
        guard count > 0 else { return }
        let last = rows.element(boundBy: count - 1)
        XCTAssertGreaterThanOrEqual(last.frame.height, 44)
        XCTAssertLessThanOrEqual(last.frame.maxY, app.tabBars.firstMatch.frame.minY,
                                 "Row \(count) of \(identifier) is under the tab bar")
    }

    func testObservatoryNavigation() {
        let app = launch()
        let date = app.buttons["planningDate"].firstMatch
        XCTAssertTrue(date.waitForExistence(timeout: 12))
        let initialDay = date.label
        let event = app.buttons["lightEventMap"].firstMatch
        XCTAssertTrue(event.waitForExistence(timeout: 5))
        capture("LiveHome")
        // "Sunset, 16:32": the map must open on that exact time.
        let eventClock = String(event.label.split(separator: ", ").last ?? "")
        event.tap()
        let slider = app.sliders["mapTimeSlider"]
        XCTAssertTrue(slider.waitForExistence(timeout: 10))
        XCTAssertTrue(app.segmentedControls.buttons["Sun"].isSelected)
        XCTAssertEqual(clock(slider), eventClock)
        goBack(app)
        XCTAssertTrue(event.waitForExistence(timeout: 5))
        XCTAssertEqual(date.label, initialDay)

        // The forecast needs the network: expect either its tiles or its unavailable state.
        let sunset = app.buttons["homeForecast.sunset"]
        let outcome = first(of: [sunset, app.staticTexts["Shooting conditions"]], timeout: 15)
        XCTAssertNotNil(outcome, "Neither a forecast nor the forecast error appeared")
        let hasForecast = outcome == sunset
        if hasForecast {
            checkVisibleRows(app, identifier: "lightEventMap", upTo: 4)
            sunset.tap()
            XCTAssertTrue(app.navigationBars["Conditions"].waitForExistence(timeout: 5))
            capture("Conditions")
            goBack(app)
        }
        for tab in ["Sun", "Moon", "Night", "Week"] {
            app.buttons[tab].firstMatch.tap()
            XCTAssertTrue(app.navigationBars[tab].waitForExistence(timeout: 5))
            XCTAssertEqual(date.label, initialDay)
            capture("Live" + tab)
            if tab == "Night" {
                // The toolbar map opens on the tab's body.
                app.navigationBars[tab].buttons["planOnMap"].tap()
                XCTAssertTrue(slider.waitForExistence(timeout: 10))
                XCTAssertTrue(app.segmentedControls.buttons["Moon"].isSelected)
                goBack(app)
                XCTAssertTrue(app.navigationBars[tab].waitForExistence(timeout: 5))
            }
        }
        if hasForecast {
            checkVisibleRows(app, identifier: "weekRow", upTo: 7)
            let segment = app.segmentedControls.buttons["Night"]
            XCTAssertTrue(segment.waitForExistence(timeout: 5))
            segment.tap()
            XCTAssertTrue(segment.isSelected)
            checkVisibleRows(app, identifier: "weekRow", upTo: 7)
            capture("WeekNight")
        } else {
            XCTAssertTrue(app.staticTexts["Forecast unavailable"].exists)
        }
    }

    func testEclipsePeakOpensInMapAndCometsLoad() {
        let app = launch()
        app.buttons["Sun"].firstMatch.tap()
        let eclipses = app.segmentedControls.buttons["Eclipses"]
        XCTAssertTrue(eclipses.waitForExistence(timeout: 5))
        eclipses.tap()
        let localPeak = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Local peak at '")).firstMatch
        let empty = app.staticTexts["No matching eclipses"]
        XCTAssertNotNil(first(of: [localPeak, empty], timeout: 5))
        capture("SunEclipses")
        if localPeak.exists {
            let time = String(localPeak.label.dropFirst("Local peak at ".count))
            let link = app.buttons["View peak on map"].firstMatch
            for _ in 0..<3 where !link.isHittable { app.swipeUp() }
            XCTAssertTrue(link.isHittable)
            link.tap()
            let slider = app.sliders["mapTimeSlider"]
            XCTAssertTrue(slider.waitForExistence(timeout: 10))
            XCTAssertEqual(slider.value as? String, time)
            XCTAssertTrue(app.segmentedControls.buttons["Sun"].isSelected)
            capture("MapEclipse")
            goBack(app)
        } else {
            // The chosen location or calendar year may have no visible eclipses.
            XCTAssertTrue(app.buttons["Check all locations"].exists)
        }
        app.buttons["Night"].firstMatch.tap()
        let comets = app.segmentedControls.buttons["Comets"]
        XCTAssertTrue(comets.waitForExistence(timeout: 5))
        comets.tap()
        let peak = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Estimated peak on '")).firstMatch
        let noComets = app.staticTexts["No comets listed for this location and date"]
        XCTAssertNotNil(first(of: [peak, noComets], timeout: 5))
        capture("NightComets")
    }

    func testSharedDayAndEventPreview() {
        let app = launch()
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
        // The first card's date, "Wed, Dec 23, 2026".
        let cardDate = app.staticTexts.matching(
            NSPredicate(format: "label MATCHES %@", "^[A-Z][a-z]{2}, [A-Z][a-z]{2} [0-9]{1,2}, [0-9]{4}$")
        ).firstMatch
        XCTAssertTrue(cardDate.exists)
        let eventDay = String(cardDate.label.dropFirst(5))
        capture("Opportunity")
        // The first result sits under the tab bar on smaller displays.
        for _ in 0..<3 where !mapLink.isHittable {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.66))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.40)))
        }
        XCTAssertTrue(mapLink.isHittable)
        capture("Alignments")
        mapLink.tap()

        // The map opens on the day of the alignment's moon event, at its moonrise or moonset. Here
        // that is the card's day: a pair only straddles midnight where the Sun sets near midnight.
        let time = app.sliders["mapTimeSlider"]
        XCTAssertTrue(time.waitForExistence(timeout: 10))
        XCTAssertTrue(app.segmentedControls.buttons["Moon"].isSelected)
        XCTAssertTrue(date.label.hasSuffix(eventDay), "\(date.label) is not \(eventDay)")
        let rows = [app.buttons["mapEvent.moonrise"], app.buttons["mapEvent.moonset"]].filter(\.exists)
        XCTAssertFalse(rows.isEmpty)
        let eventTime = clock(time)
        XCTAssertTrue(rows.contains { $0.label.contains(eventTime) }, "No Moon row at \(eventTime)")
        let preview = date.label
        capture("Map")

        // Scrubbing and the event rows change the time, never the day.
        let next = app.buttons["One minute later"]
        let step = next.isEnabled ? next : app.buttons["One minute earlier"]
        step.tap()
        XCTAssertNotEqual(clock(time), eventTime)
        XCTAssertEqual(date.label, preview)
        let row = rows[rows.count - 1]
        row.tap()
        XCTAssertTrue(row.label.contains(clock(time)))
        XCTAssertEqual(date.label, preview)

        goBack(app)
        XCTAssertTrue(opportunities.waitForExistence(timeout: 8))
        XCTAssertEqual(date.label, tomorrow)
        app.buttons["Home"].firstMatch.tap()
        XCTAssertEqual(date.label, tomorrow)
        app.buttons["Today"].firstMatch.tap()
        XCTAssertEqual(date.label, original)
        capture("Home")
    }
}
