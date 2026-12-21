import XCTest

@MainActor
final class AccessibilityTests: XCTestCase {
    /// Left out: contrast, which misjudges text over the glass bars and the dial's gradient; element
    /// detection, because the dials and charts are one element on purpose; and Dynamic Type, because
    /// the dial scales its own fixed sizes.
    private static let checks: XCUIAccessibilityAuditType = [
        .sufficientElementDescription, .hitRegion, .textClipped, .trait
    ]

    func testEveryTabPassesTheAudit() throws {
        let app = launchApp()
        XCTAssertTrue(app.buttons["homeForecast.sunset"].waitForExistence(timeout: 12))
        // Report the issues of every tab, not only the first one's.
        continueAfterFailure = true
        for tab in ["Home", "Week", "Sun", "Moon", "Night"] {
            app.buttons[tab].firstMatch.tap()
            XCTAssertTrue(app.navigationBars[tab].waitForExistence(timeout: 5))
            try XCTContext.runActivity(named: "Audit \(tab)") { _ in
                try app.performAccessibilityAudit(for: Self.checks)
            }
        }
    }
}
