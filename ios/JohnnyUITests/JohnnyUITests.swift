//
//  Johnny Castaway for iOS/iPadOS — UI tests.
//
//  Run with Scripts/ios-ui-tests.sh, which puts the game files where the
//  tests expect them. Tests that need the original files skip without.
//

import XCTest

final class JohnnyUITests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() {
        continueAfterFailure = false
        app.launchEnvironment["JC_RESET"] = "1"
        // Let a rotation finish before the app starts. On the iOS 26.0
        // simulator, starting it in the middle can leave its screen black
        // or crash SpringBoard.
        if XCUIDevice.shared.orientation != .portrait {
            XCUIDevice.shared.orientation = .portrait
            sleep(2)
        }
    }

    private func snap(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func launchPlaying() throws {
        guard let dir = ProcessInfo.processInfo.environment["JC_ASSET_DIR"] else {
            throw XCTSkip("JC_ASSET_DIR not set")
        }
        app.launchEnvironment["JC_ASSET_DIR"] = dir
        app.launch()
        XCTAssertTrue(app.staticTexts["Tap for controls"].waitForExistence(timeout: 20)
            || app.otherElements.firstMatch.exists)
        XCTAssertFalse(app.buttons["choose"].exists)
    }

    private func showControls() {
        if !app.buttons["More"].exists || !app.buttons["More"].isHittable {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).tap()
        }
        XCTAssertTrue(app.buttons["More"].waitForExistence(timeout: 5))
    }

    // MARK: - Welcome

    func testWelcomeAndHelp() {
        app.launch()
        XCTAssertTrue(app.buttons["choose"].waitForExistence(timeout: 20))
        snap("welcome-portrait")
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(2)
        snap("welcome-landscape")
        XCUIDevice.shared.orientation = .portrait
        sleep(1)
        app.buttons["How do I get the files?"].tap()
        XCTAssertTrue(app.buttons["Open the Guide"].waitForExistence(timeout: 5))
        sleep(1)
        snap("help")
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(app.buttons["choose"].waitForExistence(timeout: 5))
    }

    func testDamagedFilesAreExplained() {
        app.launchEnvironment["JC_DAMAGED"] = "1"
        app.launch()
        XCTAssertTrue(app.staticTexts["The game files from last time are damaged. Please choose them again."]
            .waitForExistence(timeout: 20), app.debugDescription)
        XCTAssertTrue(app.buttons["choose"].isHittable)
        snap("welcome-damaged")
    }

    func testWelcomeWithLargestText() {
        app.launchArguments += [
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        XCTAssertTrue(app.buttons["choose"].waitForExistence(timeout: 20))
        snap("welcome-largest-text")
        for _ in 0..<6 where !app.buttons["How do I get the files?"].isHittable { app.swipeUp() }
        XCTAssertTrue(app.buttons["How do I get the files?"].isHittable)
        snap("welcome-largest-text-end")
    }

    // MARK: - Files picker

    /// Goes to On My iPhone/iPad > JohnnyTest in the system picker.
    private func openPickerFolder() throws {
        guard ProcessInfo.processInfo.environment["JC_PICKER_FILES"] != nil else {
            throw XCTSkip("JC_PICKER_FILES not set")
        }
        XCTAssertTrue(app.buttons["choose"].waitForExistence(timeout: 20))
        app.buttons["choose"].tap()
        sleep(3)
        snap("picker-first")
        let folder = app.cells.matching(NSPredicate(format: "label BEGINSWITH 'JohnnyTest'")).firstMatch
        if !folder.waitForExistence(timeout: 3) {
            // In the tab bar on most phones, in the side strip on iPhone Duo.
            let browse = app.buttons["Browse"].firstMatch
            if browse.exists { browse.tap(); sleep(1) }
            let local = app.descendants(matching: .any)
                .matching(NSPredicate(format: "label BEGINSWITH 'On My i'")).firstMatch
            if local.waitForExistence(timeout: 5), local.isHittable { local.tap() }
        }
        XCTAssertTrue(folder.waitForExistence(timeout: 10), app.debugDescription)
        folder.tap()
        sleep(2)
        snap("picker-folder")
    }

    private func pickFile(_ prefix: String) {
        let cell = app.cells.matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
        XCTAssertTrue(cell.waitForExistence(timeout: 10), app.debugDescription)
        cell.tap()
    }

    /// Opens the picker once more, in the folder used last.
    private func reopenPickerFolder() {
        app.buttons["choose"].tap()
        if #available(iOS 26, *) { return }
        // There it opens the folder, and a moment later goes up a level.
        sleep(5)
        let folder = app.cells.matching(NSPredicate(format: "label BEGINSWITH 'JohnnyTest'")).firstMatch
        if folder.exists { folder.tap() }
        sleep(2)
    }

    func testPickFolder() throws {
        app.launch()
        try openPickerFolder()
        let open = app.buttons["Open"].firstMatch
        XCTAssertTrue(open.waitForExistence(timeout: 5) && open.isEnabled, app.debugDescription)
        open.tap()
        XCTAssertTrue(app.staticTexts["Tap for controls"].waitForExistence(timeout: 20), app.debugDescription)
        sleep(2)
        snap("playing-after-folder-import")
    }

    func testPickZip() throws {
        app.launch()
        try openPickerFolder()
        pickFile("johnny")
        let open = app.buttons["Open"].firstMatch
        if open.waitForExistence(timeout: 2), open.isEnabled { open.tap() }
        XCTAssertTrue(app.staticTexts["Tap for controls"].waitForExistence(timeout: 20), app.debugDescription)
    }

    /// One file with everything, sound included.
    func testPickInstaller() throws {
        guard let dir = ProcessInfo.processInfo.environment["JC_ASSET_DIR"],
              FileManager.default.fileExists(atPath: dir + "/johnnycastaway.exe") else {
            throw XCTSkip("no johnnycastaway.exe with the test files")
        }
        app.launch()
        try openPickerFolder()
        pickFile("Setup")
        let open = app.buttons["Open"].firstMatch
        if open.waitForExistence(timeout: 2), open.isEnabled { open.tap() }
        XCTAssertTrue(app.staticTexts["Tap for controls"].waitForExistence(timeout: 30), app.debugDescription)
        showControls()
        XCTAssertTrue(app.buttons["Turn sound off"].exists, app.debugDescription)
        snap("playing-from-installer")
    }

    func testPickUnrelatedFile() throws {
        app.launch()
        try openPickerFolder()
        pickFile("holiday")
        let open = app.buttons["Open"].firstMatch
        if open.waitForExistence(timeout: 2), open.isEnabled { open.tap() }
        XCTAssertTrue(app.staticTexts["There's no RESOURCE.MAP or RESOURCE.001 in what you chose."]
            .waitForExistence(timeout: 10), app.debugDescription)
        snap("wrong-file")
        XCTAssertTrue(app.buttons["choose"].isHittable)
    }

    func testPickFilesOneAtATime() throws {
        app.launch()
        try openPickerFolder()
        pickFile("RESOURCE.MAP")
        let open = app.buttons["Open"].firstMatch
        if open.waitForExistence(timeout: 2), open.isEnabled { open.tap() }
        XCTAssertTrue(app.staticTexts["Now choose RESOURCE.001."].waitForExistence(timeout: 10), app.debugDescription)
        snap("one-file-added")
        // The picker should reopen in the same folder.
        reopenPickerFolder()
        pickFile("RESOURCE.001")
        if open.waitForExistence(timeout: 2), open.isEnabled { open.tap() }
        XCTAssertTrue(app.staticTexts["Tap for controls"].waitForExistence(timeout: 20), app.debugDescription)
    }

    // MARK: - Player

    /// Closing the menu without choosing used to leave the bar up for good.
    func testControlsHideAfterMenuIsDismissed() throws {
        try launchPlaying()
        showControls()
        app.buttons["More"].tap()
        XCTAssertTrue(app.buttons["Start Story Over"].waitForExistence(timeout: 5))
        sleep(6)
        XCTAssertTrue(app.buttons["Start Story Over"].exists, "an open menu must stay")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.06)).tap()
        XCTAssertTrue(app.buttons["Start Story Over"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["More"].waitForNonExistence(timeout: 12))
    }

    func testLooks() throws {
        try launchPlaying()
        sleep(8)
        snap("look-Original")
        var last = "Original"
        for look in ["Smooth Colors", "Crisp Edges", "Round Edges", "Old Monitor", "Original"] {
            showControls()
            app.buttons["More"].tap()
            let menu = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Look'")).firstMatch
            XCTAssertTrue(menu.waitForExistence(timeout: 5), app.debugDescription)
            menu.tap()
            func item(_ title: String) -> XCUIElement {
                app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
            }
            XCTAssertTrue(item(look).waitForExistence(timeout: 5), app.debugDescription)
            XCTAssertTrue(item(last).isSelected, app.debugDescription)
            if look == "Old Monitor" { snap("look-menu") }
            item(look).tap()
            sleep(1)
            snap("look-\(look)-chosen")
            // Or the controls may hide just as the next round taps them.
            XCTAssertTrue(app.buttons["More"].waitForNonExistence(timeout: 12))
            last = look
        }
        // A new size has to be drawn again.
        showControls()
        app.buttons["More"].tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Look'")).firstMatch.tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Round Edges'")).firstMatch.tap()
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(2)
        snap("look-landscape")
        XCUIDevice.shared.press(.home)
        sleep(2)
        app.activate()
        sleep(3)
        snap("look-after-background")
        XCUIDevice.shared.orientation = .portrait
    }

    /// The original files hold no sound, so the button has to say what's missing.
    func testMissingSoundIsExplained() throws {
        app.launchEnvironment["JC_NO_SOUND"] = "1"
        try launchPlaying()
        showControls()
        app.buttons["Add sound"].tap()
        XCTAssertTrue(app.staticTexts["Add sound"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["choose"].isHittable)
        sleep(1)
        snap("no-sound")
    }

    /// Picking the wrong thing used to ask for RESOURCE.MAP, or to close the
    /// sheet as if it had worked.
    func testAddingSoundWithoutAnyIsExplained() throws {
        app.launchEnvironment["JC_NO_SOUND"] = "1"
        try launchPlaying()
        showControls()
        app.buttons["Add sound"].tap()
        try openPickerFolder()
        pickFile("holiday")
        let open = app.buttons["Open"].firstMatch
        if open.waitForExistence(timeout: 2), open.isEnabled { open.tap() }
        let message = app.staticTexts["There are no sounds in what you chose."]
        XCTAssertTrue(message.waitForExistence(timeout: 10), app.debugDescription)
        snap("no-sound-in-pick")
        reopenPickerFolder()
        pickFile("johnny")  // the zip with only the two game files
        if open.waitForExistence(timeout: 2), open.isEnabled { open.tap() }
        XCTAssertTrue(app.buttons["Importing…"].waitForNonExistence(timeout: 10))
        XCTAssertTrue(message.waitForExistence(timeout: 10), app.debugDescription)

        guard ProcessInfo.processInfo.environment["JC_ASSET_DIR"].map({
            FileManager.default.fileExists(atPath: $0 + "/johnnycastaway.exe") }) == true else { return }
        reopenPickerFolder()
        pickFile("Setup")
        if open.waitForExistence(timeout: 2), open.isEnabled { open.tap() }
        XCTAssertTrue(app.buttons["choose"].waitForNonExistence(timeout: 30), app.debugDescription)
        showControls()
        XCTAssertTrue(app.buttons["Turn sound off"].waitForExistence(timeout: 5), app.debugDescription)
    }

    /// With VoiceOver on, the controls used to be gone after any sheet.
    func testControlsStayForVoiceOver() throws {
        app.launchEnvironment["JC_CONTROLS_STAY"] = "1"
        try launchPlaying()
        XCTAssertTrue(app.buttons["More"].waitForExistence(timeout: 10))
        app.buttons["More"].tap()
        app.buttons["Game Files…"].tap()
        XCTAssertTrue(app.buttons["Cancel"].firstMatch.waitForExistence(timeout: 5))
        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(app.buttons["choose"].waitForNonExistence(timeout: 5))
        sleep(6)
        XCTAssertTrue(app.buttons["More"].isHittable, app.debugDescription)
    }

    func testPlayerWithLargestText() throws {
        app.launchArguments += [
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        try launchPlaying()
        sleep(3)
        snap("largest-text-hint")
        showControls()
        app.buttons["More"].tap()
        sleep(1)
        snap("largest-text-menu")
        let dates = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Pretend'")).firstMatch
        for _ in 0..<3 where !dates.isHittable { app.swipeUp() }
        dates.tap()
        let night = app.buttons["Night"].firstMatch
        XCTAssertTrue(night.waitForExistence(timeout: 5), app.debugDescription)
        night.tap()
        sleep(1)
        snap("largest-text-pretending")
    }

    /// The choices and the story have to be there the next time.
    func testChoicesSurviveARelaunch() throws {
        try launchPlaying()
        showControls()
        app.buttons["Skip to next day"].tap()
        XCTAssertTrue(app.staticTexts["Day 2 of 11"].waitForExistence(timeout: 3))
        app.buttons["More"].tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Look'")).firstMatch.tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Old Monitor'")).firstMatch.tap()
        sleep(1)
        app.terminate()
        app.launchEnvironment = [:]
        app.launch()
        sleep(6)
        XCTAssertFalse(app.buttons["choose"].exists, "the game files must still be there")
        snap("relaunched")
        showControls()
        XCTAssertTrue(app.staticTexts["Day 2 of 11"].exists, app.debugDescription)
        app.buttons["More"].tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Look'")).firstMatch.tap()
        let look = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Old Monitor'")).firstMatch
        XCTAssertTrue(look.waitForExistence(timeout: 5))
        XCTAssertTrue(look.isSelected)
    }

    /// Each date in the menu, to look at.
    func testEveryHolidayShows() throws {
        try launchPlaying()
        for date in ["Night", "Halloween", "St. Patrick's Day", "Christmas", "New Year's Eve", "Today"] {
            showControls()
            app.buttons["More"].tap()
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Pretend'")).firstMatch.tap()
            XCTAssertTrue(app.buttons[date].firstMatch.waitForExistence(timeout: 5), app.debugDescription)
            app.buttons[date].firstMatch.tap()
            XCTAssertTrue(app.buttons["More"].waitForNonExistence(timeout: 12))
            snap("date-\(date)")
        }
    }

    func testPretendingAnyDate() throws {
        // On a slow machine they could hide just before a tap.
        app.launchEnvironment["JC_CONTROLS_STAY"] = "1"
        try launchPlaying()
        func openCalendar() {
            showControls()
            app.buttons["More"].tap()
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Pretend'")).firstMatch.tap()
            let choose = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Choose a Date'")).firstMatch
            XCTAssertTrue(choose.waitForExistence(timeout: 5), app.debugDescription)
            choose.tap()
            XCTAssertTrue(app.datePickers.firstMatch.waitForExistence(timeout: 5), app.debugDescription)
            sleep(1)
        }
        let pretending = app.staticTexts.matching(NSPredicate(format: "label CONTAINS ' · '")).firstMatch

        openCalendar()
        XCTAssertFalse(app.buttons["Use the Real Date"].exists)
        snap("calendar")
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(app.datePickers.firstMatch.waitForNonExistence(timeout: 5))
        showControls()
        XCTAssertTrue(pretending.waitForExistence(timeout: 3), app.debugDescription)
        snap("pretending")

        openCalendar()
        let real = app.buttons["Use the Real Date"]
        for _ in 0..<4 where !real.isHittable { app.swipeUp() }
        snap("calendar-pretending")
        real.tap()
        XCTAssertTrue(app.datePickers.firstMatch.waitForNonExistence(timeout: 5))
        showControls()
        XCTAssertFalse(pretending.exists)
    }

    func testPlayerControls() throws {
        try launchPlaying()
        sleep(8)
        snap("player-portrait")
        showControls()
        let forward = app.buttons["Fast forward"]
        for speed in ["2×", "5×", "10×", "Normal speed", "2×"] {
            forward.tap()
            XCTAssertEqual(forward.value as? String, speed)
        }
        snap("fast-forward")
        app.buttons["Pause"].tap()
        XCTAssertTrue(app.buttons["Play"].waitForExistence(timeout: 3))
        sleep(6)
        XCTAssertTrue(app.buttons["Play"].isHittable, "controls must stay up while paused")

        // Leaving and returning must not end the user's pause.
        XCUIDevice.shared.press(.home)
        sleep(1)
        app.activate()
        XCTAssertTrue(app.buttons["Play"].waitForExistence(timeout: 5))

        app.buttons["More"].tap()
        XCTAssertTrue(app.buttons["Start Story Over"].waitForExistence(timeout: 5))
        snap("menu")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.06)).tap()
        XCTAssertTrue(app.buttons["Start Story Over"].waitForNonExistence(timeout: 5))

        // Changing the day also ends the pause.
        showControls()
        XCTAssertTrue(app.staticTexts["Day 1 of 11"].exists)
        app.buttons["Skip to next day"].tap()
        XCTAssertTrue(app.staticTexts["Day 2 of 11"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 5))
        snap("day-2")
        app.buttons["Go back a day"].tap()
        XCTAssertTrue(app.staticTexts["Day 1 of 11"].waitForExistence(timeout: 3))

        XCUIDevice.shared.orientation = .landscapeLeft
        // The bar would go in the middle of the next step.
        XCTAssertTrue(app.buttons["More"].waitForNonExistence(timeout: 12))
        snap("player-landscape")
        showControls()
        app.buttons["More"].tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Pretend'")).firstMatch.tap()
        XCTAssertTrue(app.buttons["Christmas"].waitForExistence(timeout: 5))
        app.buttons["Christmas"].tap()
        sleep(6)
        snap("christmas")
        showControls()
        app.buttons["More"].tap()
        app.buttons["Game Files…"].tap()
        XCTAssertTrue(app.buttons["choose"].waitForExistence(timeout: 5))
        sleep(1)
        snap("change-files")
        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(app.buttons["choose"].waitForNonExistence(timeout: 5))
    }
}
