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
        XCTAssertTrue(model.managedSettings.isEmpty)
        XCTAssertFalse(model.isSettingManaged(.dryRun))
        XCTAssertFalse(model.isSettingManaged(.schedule))
        XCTAssertFalse(model.isSettingManaged(.language))
        XCTAssertFalse(model.isSettingManaged(.shredder))
    }

    func testAManagedConfigLocksItsSettings() throws {
        let fixture = JunkFixture(managed: ManagedConfig(dryRun: true, language: .ukrainian))
        let model = try fixture.makeModel()

        XCTAssertTrue(model.isSettingManaged(.dryRun))
        XCTAssertTrue(model.isSettingManaged(.language))
        XCTAssertFalse(model.isSettingManaged(.shredder))
        XCTAssertEqual(model.managedSettings.count, 2)
        XCTAssertTrue(model.managedSettings.contains(.dryRun))
        XCTAssertTrue(model.managedSettings.contains(.language))
    }
}
