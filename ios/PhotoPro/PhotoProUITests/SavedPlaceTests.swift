import XCTest

@MainActor
final class SavedPlaceTests: XCTestCase {
    /// A field of the sheet in front. Settings has its own Latitude and Longitude fields behind it.
    private func sheetField(_ name: String, in app: XCUIApplication) -> XCUIElement {
        let fields = app.textFields.matching(NSPredicate(format: "label == %@ OR placeholderValue == %@", name, name))
        return fields.allElementsBoundByIndex.last(where: \.isHittable) ?? fields.firstMatch
    }

    private func rows(_ app: XCUIApplication, _ predicate: String, _ name: String) -> XCUIElementQuery {
        app.cells.containing(NSPredicate(format: "label \(predicate) %@", name))
    }

    private func openSettings(_ app: XCUIApplication) {
        let settings = app.buttons["locationSettings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 12))
        settings.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
    }

    /// The first Edit after coming back to Settings once opened an empty "Add Location" form.
    func testEditingASavedPlaceAfterReturningToSettings() {
        let app = launchApp()
        openSettings(app)
        let add = app.buttons["Add Location"].firstMatch
        scroll(to: add, in: app)
        add.tap()
        let addBar = app.navigationBars["Add Location"]
        XCTAssertTrue(addBar.waitForExistence(timeout: 5))
        for (name, text) in [("Name", "Pier"), ("Latitude", "40.7003"), ("Longitude", "-73.9967")] {
            let field = sheetField(name, in: app)
            field.tap()
            field.typeText(text)
        }
        addBar.buttons["Save"].tap()
        XCTAssertTrue(rows(app, "==", "Pier").firstMatch.waitForExistence(timeout: 5))
        goBack(app)

        openSettings(app)
        let row = rows(app, "==", "Pier").firstMatch
        scroll(to: row, in: app)
        row.swipeLeft()
        let edit = app.buttons["Edit"].firstMatch
        XCTAssertTrue(edit.waitForExistence(timeout: 5))
        edit.tap()
        let editBar = app.navigationBars["Edit Location"]
        XCTAssertTrue(editBar.waitForExistence(timeout: 5))
        XCTAssertEqual(sheetField("Name", in: app).value as? String, "Pier")
        XCTAssertEqual(sheetField("Latitude", in: app).value as? String, "40.7003")
        XCTAssertEqual(sheetField("Longitude", in: app).value as? String, "-73.9967")
        capture("EditLocation")

        // A tap at the end of the field leaves the cursor after the text.
        let name = sheetField("Name", in: app)
        name.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        name.typeText(" 2")
        editBar.buttons["Save"].tap()
        XCTAssertTrue(rows(app, "==", "Pier 2").firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(rows(app, "BEGINSWITH", "Pier").count, 1)
        capture("SavedLocations")
    }

    func testCurrentLocationIsSavedOnce() {
        let app = launchApp()
        openSettings(app)
        let save = app.buttons["Save Current Location"]
        scroll(to: save, in: app)
        save.tap()
        let saved = app.buttons["Saved"]
        XCTAssertTrue(saved.waitForExistence(timeout: 5))
        XCTAssertFalse(saved.isEnabled)
        XCTAssertFalse(save.exists)
        // The current location shows the same name, so count the coordinates only a saved row has.
        XCTAssertEqual(rows(app, "==", "40.7128, -74.0060").count, 1)
        capture("SavedCurrentLocation")
    }
}
