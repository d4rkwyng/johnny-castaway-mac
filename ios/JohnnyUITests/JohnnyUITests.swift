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
        XCTAssertFalse(app.buttons["add-files"].exists)
        XCTAssertFalse(app.buttons["choose"].exists)
    }

    /// From the empty island, which is what a new install opens with, to the
    /// screen that takes the files.
    private func openImport() {
        XCTAssertTrue(app.buttons["add-files"].waitForExistence(timeout: 20), app.debugDescription)
        app.buttons["add-files"].tap()
        XCTAssertTrue(app.buttons["choose"].waitForExistence(timeout: 5), app.debugDescription)
    }

    /// After an import: the empty island is gone, his raft comes in sight, and the
    /// show is on.
    private func waitForShow(timeout: TimeInterval = 20) {
        XCTAssertTrue(app.buttons["add-files"].waitForNonExistence(timeout: timeout), app.debugDescription)
        XCTAssertTrue(app.staticTexts["Tap to skip"].waitForExistence(timeout: 10), app.debugDescription)
        sleep(4)
        snap("arrival")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).tap()
        XCTAssertTrue(app.staticTexts["Tap for controls"].waitForExistence(timeout: 10), app.debugDescription)
    }

    private func showControls() {
        if !app.buttons["More"].exists || !app.buttons["More"].isHittable {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).tap()
        }
        XCTAssertTrue(app.buttons["More"].waitForExistence(timeout: 5))
    }

    // MARK: - Welcome

    /// Before there are files: a playing island with only a crab on it.
    func testEmptyIsland() {
        app.launch()
        XCTAssertTrue(app.buttons["add-files"].waitForExistence(timeout: 20), app.debugDescription)
        sleep(8)
        snap("island-title-writing")
        sleep(8)
        snap("island-title-written")
        sleep(8)
        snap("island-portrait")
        showControls()
        XCTAssertTrue(app.buttons["Turn sound off"].exists)
        XCTAssertFalse(app.buttons["Skip to next day"].exists)
        XCTAssertTrue(app.buttons["add-files"].isHittable)
        snap("island-controls")
        app.buttons["More"].tap()
        XCTAssertTrue(app.buttons["Add the Original Files…"].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertFalse(app.buttons["Start Story Over"].exists)
        snap("island-menu")
        app.buttons["About"].tap()
        XCTAssertTrue(app.buttons["Privacy Policy"].waitForExistence(timeout: 5), app.debugDescription)
        sleep(1)
        snap("about")
        app.buttons["License"].tap()
        XCTAssertTrue(app.navigationBars["License"].waitForExistence(timeout: 5), app.debugDescription)
        snap("license")
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["License"].waitForNonExistence(timeout: 5), app.debugDescription)
        // The simulator can't turn a folded iPhone Duo, the only phone this wide for its height.
        let turns = app.frame.width > 600 || app.frame.width / app.frame.height < 0.6
        XCUIDevice.shared.orientation = .landscapeLeft
        if turns {
            // Over the picture, the button leaves with the controls.
            XCTAssertTrue(app.buttons["add-files"].waitForNonExistence(timeout: 25), app.debugDescription)
            snap("island-landscape")
            showControls()
            XCTAssertTrue(app.buttons["add-files"].isHittable)
            snap("island-landscape-controls")
        }
        XCUIDevice.shared.orientation = .portrait
        sleep(1)
        openImport()
        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(app.buttons["choose"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["add-files"].isHittable)
        // The second time, the name is there already.
        app.launchEnvironment["JC_RESET"] = nil
        XCUIDevice.shared.orientation = .landscapeLeft
        app.launch()
        XCTAssertTrue(app.buttons["add-files"].waitForExistence(timeout: 20), app.debugDescription)
        if turns {  // On a slow machine it takes a while to turn.
            let isCentered = NSPredicate { [app] _, _ in
                abs(app.buttons["add-files"].frame.midX - app.frame.midX) < 5
            }
            _ = XCTWaiter.wait(for: [expectation(for: isCentered, evaluatedWith: nil)], timeout: 10)
        } else {
            sleep(1)
        }
        snap("island-title-again")
        if turns {
            XCTAssertEqual(app.buttons["add-files"].frame.midX, app.frame.midX, accuracy: 5)
        }
        XCUIDevice.shared.orientation = .portrait
    }

    /// The App Store's pictures of the crab's island, in the store's order. Only
    /// with TEST_RUNNER_JC_STORE_SHOTS=1. JC_STILL is explained at `StillView`.
    func testStoreScreenshots() throws {
        guard ProcessInfo.processInfo.environment["JC_STORE_SHOTS"] != nil else {
            throw XCTSkip("JC_STORE_SHOTS not set")
        }
        let pictures: [(name: String, still: String, isPortrait: Bool, hasControls: Bool)] = [
            ("dive-score", "CRAB 8;3;380;6-15-12", false, false),
            ("fire-dance", "CRAB 28;1;300;6-15-23", false, false),
            ("sunset", "CRAB 25;3;500;6-15-12", false, false),
            ("whale-controls", "CRAB 11;3;200;6-15-12", true, true),
            ("dolphins", "CRAB 10;5;180;6-15-12", false, false),
            ("rain-cloud", "CRAB 21;3;380;6-15-12", false, false),
            ("coconut-friend", "CRAB 39;1;375;6-15-12", true, false),
            ("christmas", "CRAB 28;2;290;12-24-23", false, false),
            ("halloween", "CRAB 26;5;300;10-31-23", false, false),
            ("title", "-;1;280;6-15-12", false, false),
        ]
        for (index, picture) in pictures.enumerated() {
            let wanted = picture.isPortrait ? UIDeviceOrientation.portrait : .landscapeLeft
            if XCUIDevice.shared.orientation != wanted {
                XCUIDevice.shared.orientation = wanted
                sleep(2)
            }
            app.launchEnvironment["JC_STILL"] = picture.still
            app.launchEnvironment["JC_CONTROLS_STAY"] = picture.hasControls ? "1" : nil
            app.launch()
            XCTAssertTrue(app.wait(for: .runningForeground, timeout: 20))
            sleep(4)
            snap(String(format: "store-%02d-%@", index + 1, picture.name))
        }
        XCUIDevice.shared.orientation = .portrait
    }

    func testWelcomeAndHelp() {
        app.launch()
        openImport()
        sleep(1)
        snap("welcome-portrait")
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(2)
        snap("welcome-landscape")
        XCTAssertTrue(app.buttons["How do I get the files?"].isHittable, "It needs scrolling in landscape")
        XCUIDevice.shared.orientation = .portrait
        sleep(1)
        app.buttons["How do I get the files?"].tap()
        XCTAssertTrue(app.buttons["Open the Help Page"].waitForExistence(timeout: 5))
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
        XCTAssertTrue(app.buttons["add-files"].waitForExistence(timeout: 20))
        sleep(6)
        snap("island-largest-text")
        openImport()
        sleep(1)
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
        if !app.buttons["choose"].waitForExistence(timeout: 3) { openImport() }
        app.buttons["choose"].tap()
        sleep(3)
        snap("picker-first")
        let folder = app.cells.matching(NSPredicate(format: "label BEGINSWITH 'JohnnyTest'")).firstMatch
        // The system's picker can take long to appear the first time on a slow
        // machine, so look for the way there again until it has loaded.
        for _ in 0..<5 where !folder.waitForExistence(timeout: 3) {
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

    /// The file that was tapped last.
    private var picked: XCUIElement?
    private var pickedName = ""

    private func pickFile(_ prefix: String) {
        let cell = app.cells.matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
        XCTAssertTrue(cell.waitForExistence(timeout: 10), app.debugDescription)
        picked = cell
        pickedName = prefix
        cell.tap()
        // On iOS 18 the picker can ignore this tap too. Then it's still there, with
        // nothing to open.
        let open = app.buttons["Open"].firstMatch
        if open.waitForExistence(timeout: 2), open.isEnabled { return }
        if !cell.waitForNonExistence(timeout: 3), cell.isHittable { cell.tap() }
    }

    /// Where the picker wants more than a tap on the file. On iOS 18 it can ignore
    /// a tap on the button or the file, and a second tap on the file can take the
    /// choice back. The first picker on a slow machine can even ignore every tap
    /// on its button, but the next one doesn't.
    private func pressOpen() {
        for attempt in 0..<3 {
            if pickerCloses() || attempt == 2 { return }
            // Drag it down, and begin again.
            let top = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08))
            top.press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)))
            guard app.buttons["Open"].firstMatch.waitForNonExistence(timeout: 5) else { continue }
            reopenPickerFolder()
            pickFile(pickedName)
        }
    }

    private func pickerCloses() -> Bool {
        let open = app.buttons["Open"].firstMatch
        if !open.waitForExistence(timeout: 2), isPickerGone() { return true }
        for _ in 0..<3 {
            if open.exists {
                if open.isEnabled {
                    if open.isHittable { open.tap() }
                } else if let picked, picked.exists, picked.isHittable {
                    picked.tap()
                    continue
                }
            }
            if open.waitForNonExistence(timeout: 4), isPickerGone() { return true }
        }
        return !open.exists && isPickerGone()
    }

    /// While it loads, the picker can be without its button for a moment. It's only
    /// closed when the file is gone too.
    private func isPickerGone() -> Bool {
        picked?.waitForNonExistence(timeout: 4) ?? true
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
        waitForShow()
        sleep(2)
        snap("playing-after-folder-import")
    }

    func testPickZip() throws {
        app.launch()
        try openPickerFolder()
        pickFile("johnny")
        pressOpen()
        waitForShow()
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
        pressOpen()
        waitForShow(timeout: 30)
        showControls()
        XCTAssertTrue(app.buttons["Turn sound off"].exists, app.debugDescription)
        snap("playing-from-installer")
    }

    func testPickUnrelatedFile() throws {
        app.launch()
        try openPickerFolder()
        pickFile("holiday")
        pressOpen()
        XCTAssertTrue(app.staticTexts["There's no RESOURCE.MAP or RESOURCE.001 in what you chose."]
            .waitForExistence(timeout: 10), app.debugDescription)
        snap("wrong-file")
        XCTAssertTrue(app.buttons["choose"].isHittable)
    }

    func testPickFilesOneAtATime() throws {
        app.launch()
        try openPickerFolder()
        pickFile("RESOURCE.MAP")
        pressOpen()
        XCTAssertTrue(app.staticTexts["Now choose RESOURCE.001."].waitForExistence(timeout: 10), app.debugDescription)
        snap("one-file-added")
        // The picker should reopen in the same folder.
        reopenPickerFolder()
        pickFile("RESOURCE.001")
        pressOpen()
        waitForShow()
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
            // A slow simulator can miss a tap while its menu still moves. The
            // next round checks that this look was really chosen.
            if !item(look).waitForNonExistence(timeout: 4) { item(look).tap() }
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
        pressOpen()
        let message = app.staticTexts["There are no sounds in what you chose."]
        XCTAssertTrue(message.waitForExistence(timeout: 10), app.debugDescription)
        snap("no-sound-in-pick")
        reopenPickerFolder()
        pickFile("johnny")  // the zip with only the two game files
        pressOpen()
        XCTAssertTrue(app.buttons["Importing…"].waitForNonExistence(timeout: 10))
        XCTAssertTrue(message.waitForExistence(timeout: 10), app.debugDescription)

        guard ProcessInfo.processInfo.environment["JC_ASSET_DIR"].map({
            FileManager.default.fileExists(atPath: $0 + "/johnnycastaway.exe") }) == true else { return }
        reopenPickerFolder()
        pickFile("Setup")
        pressOpen()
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

    /// Back to the empty island, also after a relaunch, and the story goes on
    /// when the files return.
    func testRemovingTheGameFiles() throws {
        app.launchEnvironment["JC_CONTROLS_STAY"] = "1"
        try launchPlaying()
        showControls()
        app.buttons["Skip to next day"].tap()
        XCTAssertTrue(app.staticTexts["Day 2 of 11"].waitForExistence(timeout: 3))

        func askToRemove() {
            app.buttons["More"].tap()
            app.buttons["Game Files…"].tap()
            let remove = app.buttons["remove"]
            XCTAssertTrue(remove.waitForExistence(timeout: 5), app.debugDescription)
            for _ in 0..<3 where !remove.isHittable { app.swipeUp() }
            sleep(1)
            snap("remove-button")
            remove.tap()
            XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 5), app.debugDescription)
        }
        askToRemove()
        snap("remove-question")
        app.alerts.buttons["Cancel"].tap()
        XCTAssertTrue(app.alerts.firstMatch.waitForNonExistence(timeout: 5))
        // In view without scrolling, or nobody would find it.
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(2)
        snap("remove-button-landscape")
        XCTAssertTrue(app.buttons["remove"].isHittable, app.debugDescription)
        XCTAssertTrue(app.buttons["How do I get the files?"].isHittable, app.debugDescription)
        XCUIDevice.shared.orientation = .portrait
        sleep(2)
        app.buttons["remove"].tap()
        XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 5), app.debugDescription)
        app.alerts.buttons["Cancel"].tap()
        XCTAssertTrue(app.alerts.firstMatch.waitForNonExistence(timeout: 5))
        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(app.buttons["choose"].waitForNonExistence(timeout: 5))
        XCTAssertFalse(app.buttons["add-files"].exists, "cancelling must keep the files")

        askToRemove()
        app.alerts.buttons["Remove"].tap()
        XCTAssertTrue(app.buttons["add-files"].waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(app.buttons["choose"].waitForNonExistence(timeout: 5))
        sleep(1)
        snap("removed")
        openImport()
        XCTAssertFalse(app.buttons["remove"].exists, "there is nothing left to remove")

        app.terminate()
        let dir = app.launchEnvironment["JC_ASSET_DIR"]
        app.launchEnvironment = ["JC_CONTROLS_STAY": "1"]
        app.launch()
        XCTAssertTrue(app.buttons["add-files"].waitForExistence(timeout: 20), app.debugDescription)

        app.terminate()
        app.launchEnvironment["JC_ASSET_DIR"] = dir
        app.launch()
        XCTAssertTrue(app.staticTexts["Day 2 of 11"].waitForExistence(timeout: 20), app.debugDescription)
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
