// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import MacGlanzScan
import TestingUtilities
import XCTest

/// SPEC-019 REQ-RUL-10: the well-known plugin directories and the merged load.
final class AppRulesTests: XCTestCase {
    private let home = URL(filePath: "/Users/test", directoryHint: .isDirectory)

    func testPluginDirectoriesAreAdminFirstThenUser() {
        let dirs = AppRules.pluginDirectories(homeDirectory: home)
        XCTAssertEqual(dirs.count, 2)
        XCTAssertEqual(dirs[0].path, "/Library/Application Support/dev.aistra.macglanz/rules.d")
        XCTAssertEqual(
            dirs[1].path,
            "/Users/test/Library/Application Support/dev.aistra.macglanz/rules.d"
        )
    }

    func testLoadAllMergesAPluginRuleOverTheBundledRules() {
        let store = MockFileStore()
        let json = #"{"rules":[{"id":"extra.cache","summary":"Extra cache","safety":"safe","rootPath":"/tmp/x","pattern":"**"}],"# +
            #""plugin":{"name":"Extra","version":"1.0","author":"IT"}}"#
        store.addFileData(
            "/Users/test/Library/Application Support/dev.aistra.macglanz/rules.d/extra.json",
            Data(json.utf8)
        )
        let audit = RecordingAuditLog()
        let result = AppRules.loadAll(fileSystem: store, homeDirectory: home, audit: audit, clock: MockClock())
        XCTAssertTrue(result.ruleSet.all.contains { $0.id == "extra.cache" })
        XCTAssertEqual(result.origin(of: "extra.cache"), result.plugins.first?.sourcePath)
        XCTAssertEqual(result.plugins.count, 1)
        XCTAssertEqual(result.plugins.first?.name, "Extra")
        XCTAssertEqual(audit.events.filter { $0.type == .ruleLoaded }.count, 1)
    }
}
