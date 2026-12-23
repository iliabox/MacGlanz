// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import XCTest

@testable import MacGlanzUI

/// SPEC-020 REQ-MDM-02: the model reports managed (locked) settings; a preview model has none.
@MainActor
final class ManagedSettingsUITests: XCTestCase {
    func testPreviewModelHasNothingManaged() {
        let model = AppModel()
        XCTAssertTrue(model.settings.managedSettings.isEmpty)
        XCTAssertFalse(model.settings.isSettingManaged(.dryRun))
        XCTAssertFalse(model.settings.isSettingManaged(.schedule))
        XCTAssertFalse(model.settings.isSettingManaged(.language))
        XCTAssertFalse(model.settings.isSettingManaged(.shredder))
    }

    func testAManagedConfigLocksItsSettings() throws {
        let fixture = JunkFixture(managed: ManagedConfig(dryRun: true, language: .ukrainian))
        let model = try fixture.makeModel()

        XCTAssertTrue(model.settings.isSettingManaged(.dryRun))
        XCTAssertTrue(model.settings.isSettingManaged(.language))
        XCTAssertFalse(model.settings.isSettingManaged(.shredder))
        XCTAssertEqual(model.settings.managedSettings.count, 2)
        XCTAssertTrue(model.settings.managedSettings.contains(.dryRun))
        XCTAssertTrue(model.settings.managedSettings.contains(.language))
    }
}
