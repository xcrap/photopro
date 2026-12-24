import XCTest

@MainActor
final class ScoringPresetFlowTests: XCTestCase {
    func testSunsetLinkSurvivesSavingAndRestoresSeparateSettings() {
        let app = launchApp()
        let sunset = app.buttons["homeForecast.sunset"]
        XCTAssertTrue(sunset.waitForExistence(timeout: 12))
        let original = sunset.value as? String
        sunset.tap()
        let link = app.descendants(matching: .any)["scoringPresets"].firstMatch
        XCTAssertTrue(app.navigationBars["Conditions"].waitForExistence(timeout: 5))
        scroll(to: link, in: app)
        link.tap()
        let new = app.buttons["newScoringPreset"]
        XCTAssertTrue(new.waitForExistence(timeout: 5))
        new.tap()
        let name = app.textFields["presetName"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Shared light\n")
        let toggle = app.switches["sunsetUsesSunrise"].firstMatch
        let wind = app.sliders["presetWeight.wind"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        let separate = wind.value as? String
        XCTAssertNotNil(separate)
        XCTAssertEqual(toggle.value as? String, "0")
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5)).tap()
        let edit = app.buttons["Edit sunrise settings"]
        XCTAssertTrue(edit.waitForExistence(timeout: 5))
        capture("LinkedSunset")
        edit.tap()
        scroll(to: wind, in: app)
        wind.adjust(toNormalizedSliderPosition: 0.75)
        XCTAssertNotEqual(wind.value as? String, separate)
        app.buttons["saveScoringPreset"].tap()
        let preset = app.buttons["selectPreset.Shared light"]
        XCTAssertTrue(preset.waitForExistence(timeout: 5))
        goBack(app)
        goBack(app)
        XCTAssertTrue(sunset.waitForExistence(timeout: 5))
        XCTAssertNotEqual(sunset.value as? String, original)
        sunset.tap()
        XCTAssertTrue(app.navigationBars["Conditions"].waitForExistence(timeout: 5))
        scroll(to: link, in: app)
        link.tap()
        let menu = app.buttons["presetMenu.Shared light"]
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        menu.tap()
        app.buttons["Edit"].tap()
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        XCTAssertEqual(toggle.value as? String, "1")
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5)).tap()
        XCTAssertTrue(wind.waitForExistence(timeout: 5))
        XCTAssertEqual(wind.value as? String, separate)
        app.buttons["saveScoringPreset"].tap()
        XCTAssertTrue(preset.waitForExistence(timeout: 5))
        goBack(app)
        goBack(app)
        XCTAssertTrue(sunset.waitForExistence(timeout: 5))
        XCTAssertEqual(sunset.value as? String, original)
    }

    func testCreateEditSwitchAndDeletePreset() {
        let app = launchApp()
        let sunset = app.buttons["homeForecast.sunset"]
        XCTAssertTrue(sunset.waitForExistence(timeout: 12))
        let original = sunset.value as? String
        app.buttons["locationSettings"].tap()
        let link = app.descendants(matching: .any)["scoringPresets"].firstMatch
        XCTAssertTrue(app.textFields["Search places"].waitForExistence(timeout: 5))
        scroll(to: link, in: app)
        link.tap()
        let add = app.buttons["newScoringPreset"]
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        add.tap()
        let name = app.textFields["presetName"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        let save = app.buttons["saveScoringPreset"]
        XCTAssertFalse(save.isEnabled)
        name.tap()
        name.typeText("Coast\n")
        let wind = app.sliders["presetWeight.wind"]
        scroll(to: wind, in: app)
        wind.adjust(toNormalizedSliderPosition: 0.6)
        capture("PresetEditor")
        save.tap()
        let coast = app.buttons["selectPreset.Coast"]
        XCTAssertTrue(coast.waitForExistence(timeout: 5))
        XCTAssertTrue(coast.isSelected)
        capture("ScoringPresets")
        goBack(app)
        goBack(app)
        XCTAssertTrue(sunset.waitForExistence(timeout: 5))
        XCTAssertNotEqual(sunset.value as? String, original)
        sunset.tap()
        XCTAssertTrue(app.navigationBars["Conditions"].waitForExistence(timeout: 5))
        scroll(to: link, in: app)
        link.tap()
        let menu = app.buttons["presetMenu.Coast"]
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        menu.tap()
        app.buttons["Edit"].tap()
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        app.segmentedControls.buttons["Night"].tap()
        XCTAssertTrue(app.sliders["presetWeight.darkness"].waitForExistence(timeout: 4))
        capture("NightPreset")
        let darkness = app.sliders["presetWeight.darkness"]
        scroll(to: darkness, in: app)
        darkness.adjust(toNormalizedSliderPosition: 0.5)
        let limit = app.switches["Limit score for moonlight"].firstMatch
        scroll(to: limit, in: app)
        limit.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        capture("PresetLimits")
        save.tap()
        let standard = app.buttons["selectPreset.PhotoPro"]
        XCTAssertTrue(standard.waitForExistence(timeout: 5))
        standard.tap()
        XCTAssertTrue(standard.isSelected)
        menu.tap()
        app.buttons["Duplicate"].tap()
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        XCTAssertEqual(name.value as? String, "Coast Copy")
        save.tap()
        let copy = app.buttons["selectPreset.Coast Copy"]
        XCTAssertTrue(copy.waitForExistence(timeout: 5))
        app.buttons["presetMenu.Coast Copy"].tap()
        app.buttons["Delete"].tap()
        app.buttons["Delete Preset"].tap()
        XCTAssertTrue(copy.waitForNonExistence(timeout: 5))
        XCTAssertTrue(standard.isSelected)
        goBack(app)
        goBack(app)
        XCTAssertTrue(sunset.waitForExistence(timeout: 5))
        XCTAssertEqual(sunset.value as? String, original)
    }
}
