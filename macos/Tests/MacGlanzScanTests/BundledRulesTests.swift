// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import MacGlanzScan
import MacGlanzSystem
import TestingUtilities
import XCTest

/// REQ-RUL-04 / REQ-JNK-02: the repository's rules load, and the app ships an exact copy.
final class BundledRulesTests: XCTestCase {
    /// `<repo>/rules`, found from this file's location.
    private var repositoryRules: URL {
        URL(filePath: #filePath)
            .deletingLastPathComponent() // MacGlanzScanTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // macos
            .deletingLastPathComponent() // repository root
            .appending(component: "rules", directoryHint: .isDirectory)
    }

    func testRepositoryRulesLoadWithoutErrors() throws {
        let rules = try RuleSet.load(
            directory: repositoryRules, fileSystem: FileManagerFileSystem(), homeDirectory: URL(filePath: "/Users/test")
        )
        XCTAssertFalse(rules.all.isEmpty)
    }

    func testBundledRulesAreAnExactCopyOfTheRepositoryRules() throws {
        let bundled = try XCTUnwrap(BundledRules.directory)
        let names = { (folder: URL) in
            try FileManagerFileSystem().contentsOfDirectory(at: folder)
                .map { $0.lastPathComponent }
                .filter { $0.hasSuffix(".json") }
                .sorted()
        }
        XCTAssertEqual(try names(bundled), try names(repositoryRules), "copy rules/*.json into Sources/MacGlanzScan/Resources/rules")
        for name in try names(repositoryRules) {
            let original = try Data(contentsOf: repositoryRules.appending(component: name))
            let copy = try Data(contentsOf: bundled.appending(component: name))
            XCTAssertEqual(copy, original, "\(name) differs from rules/\(name)")
        }
    }

    func testBundledRulesLoad() throws {
        let rules = try BundledRules.load(fileSystem: FileManagerFileSystem(), homeDirectory: URL(filePath: "/Users/test"))
        XCTAssertEqual(Set(rules.all.map(\.source)), ["browsers", "packages", "system", "tmp", "xcode"])
    }

    private func bundledRules() throws -> RuleSet {
        try BundledRules.load(fileSystem: FileManagerFileSystem(), homeDirectory: URL(filePath: "/Users/test"))
    }

    /// Caches of package managers: what they hold is downloaded again. The rules an automatic clean may
    /// use wait until nothing changed for a month; the others it never touches.
    func testPackageCacheRulesAreCarefulAboutAutomaticCleaning() throws {
        let rules = try bundledRules().all.filter { $0.source == "packages" }

        XCTAssertEqual(
            Dictionary(uniqueKeysWithValues: rules.map { ($0.id, $0.rootPath) }),
            [
                "packages.cocoapods": "~/Library/Caches/CocoaPods", "packages.go-build": "~/Library/Caches/go-build",
                "packages.go-modules": "~/go/pkg/mod/cache/download", "packages.gradle": "~/.gradle/caches",
                "packages.homebrew": "~/Library/Caches/Homebrew", "packages.npm": "~/.npm/_cacache",
                "packages.pip": "~/Library/Caches/pip", "packages.swiftpm": "~/Library/Caches/org.swift.swiftpm",
                "packages.uv": "~/.cache/uv", "packages.yarn": "~/Library/Caches/Yarn"
            ]
        )
        XCTAssertEqual(rules.filter { $0.safety == .caution }.map(\.id).sorted(), ["packages.gradle", "packages.uv"])
        for rule in rules where rule.safety == .safe {
            XCTAssertEqual(rule.minAgeDays, 30, rule.id)
        }
    }

    /// Debug symbols Xcode copies from a connected device: large, and copied again on the next connection.
    func testDeviceSupportRulesAskForCaution() throws {
        let rules = try bundledRules().all.filter { $0.id.hasPrefix("xcode.device-support") }

        XCTAssertEqual(
            rules.map(\.rootPath).sorted(),
            ["iOS", "tvOS", "watchOS"].map { "~/Library/Developer/Xcode/\($0) DeviceSupport" }
        )
        XCTAssertTrue(rules.allSatisfy { $0.safety == .caution && $0.skipWhileRunning == ["com.apple.dt.Xcode"] })
    }

    /// SPEC-021 REQ-TMP-01: the three tmp rules load with unique ids and caution safety.
    func testTmpRulesLoadWithUniqueIDsAndCautionSafety() throws {
        let rules = try BundledRules.load(fileSystem: FileManagerFileSystem(), homeDirectory: URL(filePath: "/Users/test"))
        let tmp = rules.tmpRules()
        XCTAssertEqual(tmp.all.map(\.id).sorted(), ["tmp.private-tmp", "tmp.var-folders", "tmp.var-tmp"])
        XCTAssertTrue(tmp.all.allSatisfy { $0.safety == .caution })
        XCTAssertEqual(rules.all.count, rules.excludingTmpRules().all.count + tmp.all.count)
    }

    /// SPEC-013 §7: the Firefox builds all have the same cache folder rule, so any of them holds it.
    func testFirefoxCacheIsLeftWhileAnyFirefoxBuildRuns() throws {
        let home = URL(filePath: "/Users/test", directoryHint: .isDirectory)
        let rules = try BundledRules.load(fileSystem: FileManagerFileSystem(), homeDirectory: home)
        let item = ScanItem(
            path: home.appending(path: "Library/Caches/Firefox/Profiles/a.default/cache2"), size: 1,
            category: .systemJunk, ruleID: "firefox.cache", fileID: FileIdentity(device: 1, inode: 1)
        )
        XCTAssertEqual(AutoCleanPolicy().select([item], rules: rules, conditions: .init(activity: StubActivity())).toClean, [item])

        for bundleID in ["org.mozilla.firefox", "org.mozilla.nightly", "org.mozilla.firefoxdeveloperedition"] {
            let activity = StubActivity()
            activity.run(bundleID)

            let selection = AutoCleanPolicy().select([item], rules: rules, conditions: .init(activity: activity))

            XCTAssertEqual(selection.toClean, [], bundleID)
        }
    }
}
