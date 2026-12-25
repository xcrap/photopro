import XCTest

@MainActor
final class ScoringPresetFlowTests: XCTestCase {
    func testSwitchProfileWithLargeText() {
        let app = launchApp("-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXL")
        let settings = app.buttons["locationSettings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 12))
        settings.tap()
        let presets = app.descendants(matching: .any)["scoringPresets"].firstMatch
        scroll(to: presets, in: app)
        presets.tap()
        let options = app.buttons["presetMenu.PhotoPro"]
        XCTAssertTrue(options.waitForExistence(timeout: 5))
        options.tap()
        app.buttons["Edit"].tap()
        let profile = app.descendants(matching: .any)["scoringProfile"].firstMatch
        XCTAssertTrue(profile.waitForExistence(timeout: 5))
        profile.tap()
        app.buttons["Night"].firstMatch.tap()
        let darkness = app.sliders["presetWeight.darkness"]
        scroll(to: darkness, in: app)
        XCTAssertTrue(darkness.isHittable)
    }

    func testEditingInactivePhotoProRespectsSelectionAndResetCancellation() {
        let app = launchApp()
        let sunset = app.buttons["homeForecast.sunset"]
        XCTAssertTrue(sunset.waitForExistence(timeout: 12))
        sunset.tap()
        XCTAssertTrue(app.navigationBars["Conditions"].waitForExistence(timeout: 5))
        let link = app.descendants(matching: .any)["scoringPresets"].firstMatch
        scroll(to: link, in: app)
        link.tap()
        let menu = app.buttons["presetMenu.PhotoPro"]
        let standard = app.buttons["selectPreset.PhotoPro"]
        let copy = app.buttons["selectPreset.PhotoPro Copy"]
        let save = app.buttons["saveScoringPreset"]
        let activate = app.switches["Use after saving"].firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        menu.tap()
        app.buttons["Duplicate"].tap()
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        save.tap()
        XCTAssertTrue(copy.waitForExistence(timeout: 5))
        XCTAssertTrue(copy.isSelected)

        menu.tap()
        app.buttons["Edit"].tap()
        XCTAssertTrue(activate.waitForExistence(timeout: 5))
        XCTAssertEqual(activate.value as? String, "0")
        let toggle = app.switches["sunsetUsesSunrise"].firstMatch
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5)).tap()
        save.tap()
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        XCTAssertTrue(copy.isSelected)
        XCTAssertEqual(standard.value as? String, "Edited default")
        menu.tap()
        app.buttons["Reset to Original"].tap()
        XCTAssertTrue(app.buttons["Reset PhotoPro"].waitForExistence(timeout: 5))
        capture("ConfirmPhotoProReset")
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["Reset PhotoPro"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(copy.isSelected)
        XCTAssertEqual(standard.value as? String, "Edited default")

        menu.tap()
        app.buttons["Edit"].tap()
        XCTAssertTrue(activate.waitForExistence(timeout: 5))
        XCTAssertEqual(toggle.value as? String, "1")
        activate.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5)).tap()
        save.tap()
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        XCTAssertTrue(standard.isSelected)
        XCTAssertFalse(copy.isSelected)
    }

    func testEditAndResetPhotoPro() {
        let app = launchApp()
        let sunset = app.buttons["homeForecast.sunset"]
        XCTAssertTrue(sunset.waitForExistence(timeout: 12))
        let original = sunset.value as? String
        let menu = app.buttons["presetMenu.PhotoPro"]
        let standard = app.buttons["selectPreset.PhotoPro"]
        func openPresets() {
            sunset.tap()
            XCTAssertTrue(app.navigationBars["Conditions"].waitForExistence(timeout: 5))
            let link = app.descendants(matching: .any)["scoringPresets"].firstMatch
            scroll(to: link, in: app)
            link.tap()
            XCTAssertTrue(menu.waitForExistence(timeout: 5))
            XCTAssertTrue(standard.isSelected)
        }
        openPresets()
        menu.tap()
        app.buttons["Edit"].tap()
        XCTAssertTrue(app.navigationBars["Edit PhotoPro"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.textFields["presetName"].exists)
        let wind = app.sliders["presetWeight.wind"]
        scroll(to: wind, in: app)
        wind.adjust(toNormalizedSliderPosition: 0.75)
        let edited = wind.value as? String
        XCTAssertNotNil(edited)
        capture("EditPhotoPro")
        app.buttons["saveScoringPreset"].tap()
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        XCTAssertEqual(standard.value as? String, "Edited default")
        goBack(app)
        goBack(app)
        XCTAssertTrue(sunset.waitForExistence(timeout: 5))
        XCTAssertNotEqual(sunset.value as? String, original)

        openPresets()
        app.buttons["newScoringPreset"].tap()
        XCTAssertTrue(app.textFields["presetName"].waitForExistence(timeout: 5))
        scroll(to: wind, in: app)
        XCTAssertEqual(wind.value as? String, edited)
        app.buttons["Cancel"].tap()
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        menu.tap()
        let reset = app.buttons["Reset to Original"]
        XCTAssertTrue(reset.waitForExistence(timeout: 5))
        capture("PhotoProOptions")
        reset.tap()
        let confirm = app.buttons["Reset PhotoPro"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssertTrue(confirm.waitForNonExistence(timeout: 5))
        XCTAssertEqual(standard.value as? String, "Default")
        XCTAssertTrue(standard.isSelected)
        goBack(app)
        goBack(app)
        XCTAssertTrue(sunset.waitForExistence(timeout: 5))
        XCTAssertEqual(sunset.value as? String, original)
    }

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
        let needsScroll = !wind.exists || !wind.isHittable
        if needsScroll { scroll(to: wind, in: app) }
        let separate = wind.value as? String
        // Only undo a scroll we made. Pulling down from the top dismisses the editor sheet.
        if needsScroll { dragForm(in: app, from: 0.24, to: 0.87) }
        XCTAssertNotNil(separate)
        XCTAssertEqual(toggle.value as? String, "0")
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5)).tap()
        let edit = app.buttons["Edit sunrise settings"]
        XCTAssertEqual(toggle.value as? String, "1")
        scroll(to: edit, in: app)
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
        scroll(to: wind, in: app)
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
        let darkness = app.sliders["presetWeight.darkness"]
        scroll(to: darkness, in: app)
        XCTAssertTrue(darkness.isHittable)
        capture("NightPreset")
        darkness.adjust(toNormalizedSliderPosition: 0.5)
        let limit = app.switches["Limit score for moonlight"].firstMatch
        for _ in 0..<4 {
            if limit.exists && limit.isHittable { break }
            dragForm(in: app, from: 0.8, to: 0.2)
        }
        XCTAssertTrue(limit.isHittable)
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
        let copyOptions = app.buttons["presetMenu.Coast Copy"]
        copyOptions.tap()
        app.buttons["Delete"].tap()
        let confirmDelete = app.alerts.buttons["Delete Preset"]
        XCTAssertTrue(confirmDelete.waitForExistence(timeout: 5))
        app.alerts.buttons["Cancel"].tap()
        XCTAssertTrue(confirmDelete.waitForNonExistence(timeout: 5))
        XCTAssertTrue(copy.isSelected)
        copyOptions.tap()
        app.buttons["Delete"].tap()
        XCTAssertTrue(confirmDelete.waitForExistence(timeout: 5))
        confirmDelete.tap()
        XCTAssertTrue(copy.waitForNonExistence(timeout: 5))
        XCTAssertTrue(standard.isSelected)
        goBack(app)
        goBack(app)
        XCTAssertTrue(sunset.waitForExistence(timeout: 5))
        XCTAssertEqual(sunset.value as? String, original)
    }

    /// Drag in the margin so a weight slider cannot intercept the gesture.
    private func dragForm(in app: XCUIApplication, from start: CGFloat, to end: CGFloat) {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: start))
            .press(forDuration: 0.03, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: end)))
    }
}
