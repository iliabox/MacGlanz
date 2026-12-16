// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import TestingUtilities
import XCTest

/// SPEC-019: plugin rule directories — merge order, per-file validation, symlink refusal,
/// audit logging and the plugin metadata list.
final class RulePluginTests: XCTestCase {
    private let home = URL(filePath: "/Users/test", directoryHint: .isDirectory)
    private let adminDir = URL(filePath: "/Library/Application Support/dev.aistra.macglanz/rules.d", directoryHint: .isDirectory)
    private let userDir = URL(filePath: "/Users/test/Library/Application Support/dev.aistra.macglanz/rules.d",
                             directoryHint: .isDirectory)
    private let bundledDir = URL(filePath: "/bundled/rules", directoryHint: .isDirectory)

    private func ruleJSON(_ id: String, root: String = "/tmp/x", pattern: String = "**", safety: String = "safe") -> String {
        #"{"id":"\#(id)","summary":"S","safety":"\#(safety)","rootPath":"\#(root)","pattern":"\#(pattern)"}"#
    }

    private func pluginJSON(
        _ id: String, name: String = "My Plugin", version: String = "1.0", author: String = "Ann", safety: String = "safe"
    ) -> String {
        #"{"rules":[\#(ruleJSON(id, safety: safety))],"plugin":{"name":"\#(name)","version":"\#(version)","author":"\#(author)"}}"#
    }

    private func load(
        _ store: MockFileStore, audit: RecordingAuditLog? = nil, clock: MockClock = MockClock()
    ) -> PluginLoadResult {
        PluginRuleLoader.load(
            bundledDirectory: bundledDir,
            pluginDirectories: [adminDir, userDir],
            fileSystem: store,
            homeDirectory: home,
            audit: audit,
            clock: clock
        )
    }

    private func storeWithBundled() -> MockFileStore {
        let store = MockFileStore()
        let json = #"{"rules":[\#(ruleJSON("bundled.one"))]}"#
        store.addFileData("/bundled/rules/core.json", Data(json.utf8))
        return store
    }

    func testParsesOptionalPluginMetadata() throws {
        let withPlugin = try RuleSet.parse(
            json: Data(pluginJSON("a.one").utf8), source: "p", homeDirectory: home
        )
        XCTAssertEqual(withPlugin.rules.map(\.id), ["a.one"])
        XCTAssertEqual(withPlugin.plugin, PluginMetadata(name: "My Plugin", version: "1.0", author: "Ann"))

        let without = try RuleSet.parse(json: Data(#"{"rules":[\#(ruleJSON("a.one"))]}"#.utf8), source: "p", homeDirectory: home)
        XCTAssertNil(without.plugin)

        XCTAssertThrowsError(try RuleSet.parse(
            json: Data(#"{"rules": [], "plugin": {"name": 3}}"#.utf8), source: "p", homeDirectory: home
        ))
    }

    func testPluginRulesMergeBeforeBundledAndWinOnIdConflicts() {
        let store = storeWithBundled()
        store.addFileData(
            "/Library/Application Support/dev.aistra.macglanz/rules.d/admin.json",
            Data(pluginJSON("admin.one").utf8)
        )
        store.addFileData(
            "/Users/test/Library/Application Support/dev.aistra.macglanz/rules.d/user.json",
            Data(pluginJSON("user.one").utf8)
        )
        // Same id as the bundled rule: the plugin (higher-priority dir) wins (REQ-RUL-10, §6).
        store.addFileData(
            "/Users/test/Library/Application Support/dev.aistra.macglanz/rules.d/shadow.json",
            Data(pluginJSON("bundled.one").utf8)
        )
        let result = load(store)
        // Plugin files load in file-name order within a directory: shadow.json before user.json.
        XCTAssertEqual(result.ruleSet.all.map(\.id), ["admin.one", "bundled.one", "user.one"])
        XCTAssertEqual(result.origin(of: "bundled.one"), userDir.appending(component: "shadow.json").path)
        XCTAssertEqual(result.origin(of: "admin.one"), adminDir.appending(component: "admin.json").path)
        XCTAssertTrue(result.errors.isEmpty, "\(result.errors)")
    }

    func testAdminDirWinsOverUserDirOnTheSameId() {
        let store = storeWithBundled()
        store.addFileData(
            "/Library/Application Support/dev.aistra.macglanz/rules.d/a.json", Data(pluginJSON("same.id").utf8)
        )
        store.addFileData(
            "/Users/test/Library/Application Support/dev.aistra.macglanz/rules.d/b.json", Data(pluginJSON("same.id").utf8)
        )
        let result = load(store)
        XCTAssertEqual(result.ruleSet.all.map(\.id), ["same.id", "bundled.one"])
        XCTAssertEqual(result.origin(of: "same.id"), adminDir.appending(component: "a.json").path)
    }

    func testBrokenPluginFileIsReportedByNameAndNeverPartiallyApplied() {
        let store = storeWithBundled()
        store.addFileData(
            "/Users/test/Library/Application Support/dev.aistra.macglanz/rules.d/broken.json",
            Data(#"{"rules":[\#(ruleJSON("broken.one")), {"id":"bad"}]}"#.utf8)
        )
        store.addFileData(
            "/Users/test/Library/Application Support/dev.aistra.macglanz/rules.d/good.json",
            Data(pluginJSON("good.one").utf8)
        )
        let result = load(store)
        XCTAssertEqual(result.ruleSet.all.map(\.id), ["good.one", "bundled.one"])
        XCTAssertEqual(result.errors.count, 1)
        XCTAssertTrue(result.errors.first?.contains("broken.json") == true, "\(result.errors)")
        XCTAssertFalse(result.ruleSet.all.contains { $0.id == "broken.one" })
    }

    func testDuplicateIdInsideOnePluginDirIsAnErrorForThatFile() {
        let store = storeWithBundled()
        store.addFileData(
            "/Users/test/Library/Application Support/dev.aistra.macglanz/rules.d/a.json", Data(pluginJSON("dup.one").utf8)
        )
        store.addFileData(
            "/Users/test/Library/Application Support/dev.aistra.macglanz/rules.d/b.json",
            Data(#"{"rules":[\#(ruleJSON("dup.one")), \#(ruleJSON("b.two"))]}"#.utf8)
        )
        let result = load(store)
        XCTAssertEqual(result.ruleSet.all.map(\.id), ["dup.one", "bundled.one"])
        XCTAssertEqual(result.errors.count, 1)
        XCTAssertTrue(result.errors.first?.contains("b.json") == true, "\(result.errors)")
        XCTAssertFalse(result.ruleSet.all.contains { $0.id == "b.two" })
    }

    func testSymlinkedRuleFileIsRefused() {
        let store = storeWithBundled()
        store.addSymbolicLink("/Users/test/Library/Application Support/dev.aistra.macglanz/rules.d/evil.json")
        let result = load(store)
        XCTAssertEqual(result.ruleSet.all.map(\.id), ["bundled.one"])
        XCTAssertEqual(result.errors.count, 1)
        XCTAssertTrue(result.errors.first?.contains("symlink") == true, "\(result.errors)")
    }

    func testMissingPluginDirIsSilentAndUnreadableDirIsAWarning() {
        let store = storeWithBundled()
        // No plugin dirs at all: normal, no errors and no warnings.
        let quiet = load(store)
        XCTAssertTrue(quiet.errors.isEmpty)
        XCTAssertTrue(quiet.warnings.isEmpty)
        XCTAssertEqual(quiet.ruleSet.all.map(\.id), ["bundled.one"])

        store.addUnreadableDirectory("/Library/Application Support/dev.aistra.macglanz/rules.d")
        store.addFileData(
            "/Users/test/Library/Application Support/dev.aistra.macglanz/rules.d/user.json",
            Data(pluginJSON("user.one").utf8)
        )
        let result = load(store)
        XCTAssertEqual(result.ruleSet.all.map(\.id), ["user.one", "bundled.one"])
        XCTAssertEqual(result.warnings.count, 1)
        XCTAssertTrue(result.warnings.first?.contains("rules.d") == true, "\(result.warnings)")
        XCTAssertTrue(result.errors.isEmpty, "\(result.errors)")
    }

    func testEveryLoadedPluginFileIsLoggedWithFileAndCount() {
        let store = storeWithBundled()
        store.addFileData(
            "/Users/test/Library/Application Support/dev.aistra.macglanz/rules.d/p.json",
            Data(pluginJSON("p.one").utf8)
        )
        let audit = RecordingAuditLog()
        let clock = MockClock()
        let result = load(store, audit: audit, clock: clock)
        XCTAssertEqual(result.ruleSet.all.map(\.id), ["p.one", "bundled.one"])
        let ruleLoaded = audit.events.filter { $0.type == .ruleLoaded }
        XCTAssertEqual(ruleLoaded.count, 1)
        XCTAssertEqual(ruleLoaded.first?.actor, .user)
        XCTAssertEqual(ruleLoaded.first?.time, clock.now())
        XCTAssertEqual(ruleLoaded.first?.details["count"], "1")
        XCTAssertTrue(ruleLoaded.first?.details["file"]?.contains("p.json") == true, "\(ruleLoaded.first?.details ?? [:])")
    }

    func testPluginMetadataIsListedAsPluginInfo() {
        let store = storeWithBundled()
        store.addFileData(
            "/Users/test/Library/Application Support/dev.aistra.macglanz/rules.d/p.json",
            Data(pluginJSON("p.one", name: "Cache Pack", version: "2.1", author: "IT").utf8)
        )
        store.addFileData(
            "/Users/test/Library/Application Support/dev.aistra.macglanz/rules.d/plain.json",
            Data(#"{"rules":[\#(ruleJSON("plain.one"))]}"#.utf8)
        )
        let result = load(store)
        XCTAssertEqual(result.plugins.count, 2)
        XCTAssertEqual(result.plugins.first?.name, "Cache Pack")
        XCTAssertEqual(result.plugins.first?.version, "2.1")
        XCTAssertEqual(result.plugins.first?.author, "IT")
        XCTAssertEqual(result.plugins.first?.ruleCount, 1)
        XCTAssertTrue(result.plugins.first?.sourcePath.contains("p.json") == true)
        // A file without a plugin block is listed under its file name.
        XCTAssertEqual(result.plugins.last?.name, "plain")
        XCTAssertEqual(result.plugins.last?.version, "")
        XCTAssertEqual(result.filesLoaded, 3) // 2 plugin files + 1 bundled file
    }

    func testNeverAutoPluginRulesStayOutOfSmartScan() {
        let store = storeWithBundled()
        store.addFileData(
            "/Users/test/Library/Application Support/dev.aistra.macglanz/rules.d/p.json",
            Data(pluginJSON("p.risky", safety: "neverAuto").utf8)
        )
        let result = load(store)
        XCTAssertEqual(result.ruleSet.smartScanRules().all.map(\.id), ["bundled.one"])
        XCTAssertEqual(result.ruleSet.smartScanRules(optedIn: ["p.risky"]).all.map(\.id), ["p.risky", "bundled.one"])
    }
}
