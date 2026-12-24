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

    /// One line that is too long for the screen pushes the whole page past both edges.
    func testTheLargestTextStaysOnTheScreen() throws {
        let app = launchApp("-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL")
        XCTAssertTrue(app.navigationBars["Home"].waitForExistence(timeout: 12))
        continueAfterFailure = true
        for tab in ["Home", "Week", "Sun", "Moon", "Night"] {
            app.buttons[tab].firstMatch.tap()
            XCTAssertTrue(app.navigationBars[tab].waitForExistence(timeout: 5))
            let page = try app.snapshot()
            for element in texts(in: page) where element.frame.minX < -1 || element.frame.maxX > page.frame.maxX + 1 {
                XCTFail("\(tab): \"\(element.label)\" reaches from \(element.frame.minX) to \(element.frame.maxX)")
            }
        }
    }

    /// Without those of a row inside the page that scrolls sideways.
    private func texts(in element: any XCUIElementSnapshot, isInPage: Bool = false) -> [any XCUIElementSnapshot] {
        let scrolls = element.elementType == .scrollView
        if scrolls, isInPage { return [] }
        let isText = [.staticText, .button].contains(element.elementType) && !element.frame.isEmpty
        return (isText ? [element] : []) + element.children.flatMap { texts(in: $0, isInPage: isInPage || scrolls) }
    }
}
