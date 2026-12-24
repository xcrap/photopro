import XCTest

@MainActor
extension XCTestCase {
    /// Starts the app in its UI test mode (UITestLaunch.swift): New York with GPS off, nothing kept
    /// from an earlier run and a canned forecast.
    func launchApp(_ extraArguments: String...) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting"] + extraArguments
        app.launch()
        return app
    }

    func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func goBack(_ app: XCUIApplication) {
        app.navigationBars.buttons["BackButton"].firstMatch.tap()
    }

    /// Drags the page up, without the momentum of a swipe, until the element can be tapped.
    func scroll(to element: XCUIElement, in app: XCUIApplication) {
        drag(to: element, in: app, from: 0.66, to: 0.40)
    }

    /// The same towards the top of the page.
    func scrollBack(to element: XCUIElement, in app: XCUIApplication) {
        drag(to: element, in: app, from: 0.40, to: 0.66)
    }

    private func drag(to element: XCUIElement, in app: XCUIApplication, from start: CGFloat, to end: CGFloat) {
        for _ in 0..<8 {
            if element.exists && element.isHittable { return }
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: start))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: end)))
        }
    }
}
