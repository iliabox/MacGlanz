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
        XCTAssertEqual(model.language, .german)
        XCTAssertFalse(model.languageNeedsRestart)
    }

    func testChoosingALanguageStoresItAndAsksForARestart() throws {
        let fixture = JunkFixture()
        let model = try fixture.makeModel()

        model.setLanguage(.french)

        XCTAssertEqual(fixture.preferences.language, .french)
        XCTAssertEqual(model.language, .french)
        XCTAssertTrue(model.languageNeedsRestart)
    }

    func testGoingBackToTheRunningLanguageNeedsNoRestart() throws {
        let model = try JunkFixture().makeModel()
        model.setLanguage(.italian)
        model.setLanguage(.system)
        XCTAssertFalse(model.languageNeedsRestart)
    }

    func testRestartNowRelaunches() throws {
        let fixture = JunkFixture()
        let model = try fixture.makeModel()
        model.setLanguage(.spanish)

        model.restartToApplyLanguage()

        XCTAssertEqual(fixture.relauncher.relaunchCount, 1)
    }

    func testSameAsSystemIsLocalizedAndLanguagesUseTheirOwnNames() {
        XCTAssertEqual(AppLanguage.ukrainian.title, "Українська")
        XCTAssertFalse(AppLanguage.system.title.isEmpty)
        XCTAssertNotEqual(AppLanguage.system.title, "system")
    }
}
