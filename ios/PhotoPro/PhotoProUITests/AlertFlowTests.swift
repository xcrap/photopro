import XCTest

@MainActor
final class AlertFlowTests: XCTestCase {
    func testAlertSettings() {
        let app = launchApp()
        XCTAssertTrue(app.buttons["locationSettings"].waitForExistence(timeout: 12))
        app.buttons["locationSettings"].tap()
        let alerts = app.descendants(matching: .any)["alertSettings"].firstMatch
        XCTAssertTrue(app.textFields["Search places"].waitForExistence(timeout: 5))
        scroll(to: alerts, in: app)
        alerts.tap()

        let master = app.switches["alertsSwitch"].firstMatch
        XCTAssertTrue(master.waitForExistence(timeout: 5))
        XCTAssertEqual(master.value as? String, "0")
        XCTAssertFalse(app.steppers.firstMatch.exists)
        // The label takes no taps: the switch itself is at the end of the row.
        master.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()

        let stepper = app.steppers.firstMatch
        XCTAssertTrue(stepper.waitForExistence(timeout: 5))
        XCTAssertEqual(master.value as? String, "1")
        let increment = stepper.buttons.element(boundBy: 1)
        XCTAssertEqual(increment.value as? String, "80")
        increment.tap()
        XCTAssertEqual(increment.value as? String, "85")
        capture("Alerts")

        // The countdown has a switch of its own, and the mornings come with it.
        let countdown = app.switches["countdownSwitch"].firstMatch
        for _ in 0..<4 where !(countdown.exists && countdown.isHittable) { app.swipeUp() }
        XCTAssertEqual(countdown.value as? String, "0")
        XCTAssertFalse(app.switches["Mornings too"].exists)
        countdown.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        XCTAssertTrue(app.switches["Mornings too"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(countdown.value as? String, "1")
        capture("Countdown")

        goBack(app)
        XCTAssertTrue(alerts.waitForExistence(timeout: 5))
        capture("SettingsWithAlerts")
    }

    func testATappedAlertOpensItsMoment() {
        let app = launchApp("-openAlert")
        let slider = app.sliders["mapTimeSlider"]
        XCTAssertTrue(slider.waitForExistence(timeout: 15))
        let value = slider.value as? String ?? ""
        XCTAssertTrue(value.hasPrefix("6:00 PM") || value.hasPrefix("18:00"), value)
        capture("AlertOpened")
        // Back leads to Home, not out of the app's usual pages.
        goBack(app)
        XCTAssertTrue(app.buttons["planningDate"].firstMatch.waitForExistence(timeout: 5))
    }
}
