// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import XCTest

@testable import MacGlanzUI

/// SPEC-019 REQ-RUL-11: Settings → Rules data on the model (preview has no services).
@MainActor
final class PluginRulesUITests: XCTestCase {
    func testPreviewModelHasNoPluginsAndPointsAtTheUserRulesD() {
        let model = AppModel()
        XCTAssertTrue(model.loadedPluginRules.isEmpty)
        XCTAssertTrue(model.userPluginDirectoryPath.contains("Library/Application Support/dev.aistra.macglanz/rules.d"))
        XCTAssertEqual(model.junkRuleCount, 0)
    }
}
