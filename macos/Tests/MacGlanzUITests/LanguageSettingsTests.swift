// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
@testable import MacGlanzUI
import TestingUtilities
import XCTest

/// Settings → Language (owner decision): "Same as System" or one of the 7 languages,
/// applied after a restart, with a Restart Now button.
@MainActor
final class LanguageSettingsTests: XCTestCase {
    func testStartsWithTheStoredLanguage() throws {
        let fixture = JunkFixture(preferences: InMemoryPreferencesStore(language: .german))
        let model = try fixture.makeModel()
        XCTAssertEqual(model.settings.language, .german)
        XCTAssertFalse(model.settings.languageNeedsRestart)
    }

    func testChoosingALanguageStoresItAndAsksForARestart() throws {
        let fixture = JunkFixture()
        let model = try fixture.makeModel()

        model.settings.setLanguage(.french)

        XCTAssertEqual(fixture.preferences.language, .french)
        XCTAssertEqual(model.settings.language, .french)
        XCTAssertTrue(model.settings.languageNeedsRestart)
    }

    func testGoingBackToTheRunningLanguageNeedsNoRestart() throws {
        let model = try JunkFixture().makeModel()
        model.settings.setLanguage(.italian)
        model.settings.setLanguage(.system)
        XCTAssertFalse(model.settings.languageNeedsRestart)
    }

    func testRestartNowRelaunches() throws {
        let fixture = JunkFixture()
        let model = try fixture.makeModel()
        model.settings.setLanguage(.spanish)

        model.settings.restartToApplyLanguage()

        XCTAssertEqual(fixture.relauncher.relaunchCount, 1)
    }

    func testSameAsSystemIsLocalizedAndLanguagesUseTheirOwnNames() {
        XCTAssertEqual(AppLanguage.ukrainian.title, "Українська")
        XCTAssertFalse(AppLanguage.system.title.isEmpty)
        XCTAssertNotEqual(AppLanguage.system.title, "system")
    }
}
