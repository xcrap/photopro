import XCTest

@MainActor
final class PlanningFlowTests: XCTestCase {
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
        let app = launchApp()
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
        let app = launchApp()
        let date = app.buttons["planningDate"].firstMatch
        XCTAssertTrue(date.waitForExistence(timeout: 12))
        let initialDay = date.label
        let event = app.buttons["lightEventMap"].firstMatch
        XCTAssertTrue(event.waitForExistence(timeout: 5))
        capture("LiveHome")
        // The scores and the way to a better day come before any scrolling.
        let sunset = app.buttons["homeForecast.sunset"]
        XCTAssertTrue(sunset.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["homeForecast.night"].exists)
        XCTAssertTrue(app.buttons["homeForecast.sunrise"].exists)
        XCTAssertTrue(sunset.isHittable)
        XCTAssertTrue(app.buttons["nextEventMap"].isHittable)
        scroll(to: event, in: app)
        capture("LiveHomeTimeline")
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

        scrollBack(to: sunset, in: app)
        sunset.tap()
        XCTAssertTrue(app.navigationBars["Conditions"].waitForExistence(timeout: 5))
        capture("Conditions")
        goBack(app)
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
        // The whole week is on one screen, and its best light leads to the conditions.
        XCTAssertEqual(app.buttons.matching(identifier: "weekCell.night").count, 7)
        for profile in ["sunrise", "sunset", "night"] {
            checkVisibleRows(app, identifier: "weekCell." + profile, upTo: 7)
        }
        app.buttons["weekBest"].tap()
        XCTAssertTrue(app.navigationBars["Conditions"].waitForExistence(timeout: 5))
        capture("WeekBest")
    }

    func testTheTrackMovesTheTimeAndTonightLeadsToTheMeteors() {
        let app = launchApp()
        let next = app.buttons["nextEventMap"].firstMatch
        XCTAssertTrue(next.waitForExistence(timeout: 12))
        next.tap()
        let slider = app.sliders["mapTimeSlider"]
        XCTAssertTrue(slider.waitForExistence(timeout: 10))
        let date = app.buttons["planningDate"].firstMatch
        let day = date.label
        // A tap anywhere on the track goes there: the middle of a day of 24 hours is noon.
        slider.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(["11:5", "12:0"].contains { clock(slider).hasPrefix($0) }, clock(slider))
        // A drag from the thumb follows the finger.
        slider.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.1, thenDragTo: slider.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.5)))
        XCTAssertTrue(clock(slider).hasPrefix("5:") || clock(slider).hasPrefix("6:"), clock(slider))
        XCTAssertTrue(clock(slider).hasSuffix("PM"), clock(slider))
        XCTAssertEqual(date.label, day)
        capture("MapTrack")
        goBack(app)

        app.buttons["Night"].firstMatch.tap()
        XCTAssertTrue(app.segmentedControls.buttons["Tonight"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.segmentedControls.buttons["Tonight"].isSelected)
        let shower = app.buttons["nextShower"]
        scroll(to: shower, in: app)
        capture("NightTonight")
        shower.tap()
        XCTAssertTrue(app.segmentedControls.buttons["Meteors"].isSelected)
    }

    func testEclipsePeakOpensInMapAndCometsLoad() {
        let app = launchApp()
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
            // The coming years may have no eclipse visible from New York.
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

    func testAMilkyWayPeriodOpensItsBestNight() {
        let app = launchApp()
        app.buttons["Night"].firstMatch.tap()
        let section = app.segmentedControls.buttons["Milky Way"]
        XCTAssertTrue(section.waitForExistence(timeout: 5))
        section.tap()
        XCTAssertTrue(section.isSelected)
        // Seen from New York the core has its season every year, so there is always a next window.
        let window = app.descendants(matching: .any)["milkyWayWindow"].firstMatch
        XCTAssertTrue(window.waitForExistence(timeout: 15))
        capture("NightMilkyWay")
        let date = app.buttons["planningDate"].firstMatch
        let today = date.label
        // The last one listed cannot start tonight.
        let period = app.buttons.matching(identifier: "milkyWayPeriod").element(boundBy: 2)
        for _ in 0..<4 where !(period.exists && period.isHittable) { app.swipeUp() }
        XCTAssertTrue(period.isHittable)
        period.tap()
        for _ in 0..<4 where !date.isHittable { app.swipeDown() }
        XCTAssertNotEqual(date.label, today)
        XCTAssertTrue(window.label.hasPrefix("Milky Way core"), window.label)
        capture("NightMilkyWayPeriod")
    }

    func testMoonSectionMenu() {
        let app = launchApp()
        app.buttons["Moon"].firstMatch.tap()
        let more = app.buttons["More"].firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 5))
        more.tap()
        let moons = app.buttons["Full moons"].firstMatch
        XCTAssertTrue(moons.waitForExistence(timeout: 5))
        moons.tap()
        XCTAssertTrue(moons.isSelected)
        app.buttons["Overview"].firstMatch.tap()
        XCTAssertTrue(more.waitForExistence(timeout: 5))
    }

    func testSharedDayAndEventPreview() {
        let app = launchApp()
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
        scroll(to: mapLink, in: app)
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
