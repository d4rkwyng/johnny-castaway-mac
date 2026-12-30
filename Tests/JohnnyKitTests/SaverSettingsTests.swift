//
//  The screensaver's own settings, saved the way macOS wants it.
//

import Foundation
import ScreenSaver
import Testing
@testable import JohnnyKit
@testable import JohnnySaver

@Suite struct SaverSettingsTests {
    /// A module name of its own, removed again afterwards.
    private func withModule(_ body: (String) throws -> Void) rethrows {
        let name = "test.jc-saver-\(UUID().uuidString)"
        defer {
            let defaults = ScreenSaverDefaults(forModuleWithName: name)
            for key in ["soundEnabled"] + PictureLook.allKeys + StoryKeeper.allKeys {
                defaults?.removeObject(forKey: key)
            }
            defaults?.synchronize()
        }
        try body(name)
    }

    @Test func optionsAreThereNextTime() {
        withModule { name in
            #expect(SaverSettings(moduleName: name).soundEnabled)
            #expect(SaverSettings(moduleName: name).look == .original)

            let settings = SaverSettings(moduleName: name)
            settings.soundEnabled = false
            settings.look = .smoothColors

            #expect(!SaverSettings(moduleName: name).soundEnabled)
            #expect(SaverSettings(moduleName: name).look == .smoothColors)
        }
    }

    @Test func theStoryIsThereNextTime() throws {
        try withModule { name in
            func story() throws -> StoryKeeper {
                StoryKeeper(defaults: try #require(SaverSettings(moduleName: name).defaults))
            }
            try story().progress = StoryKeeper.beginning(ofDay: 7)
            #expect(try story().progress.chapter == 7)

            SaverSettings(moduleName: name).resetStory()
            #expect(try story().progress.chapter == 1)
        }
    }
}
