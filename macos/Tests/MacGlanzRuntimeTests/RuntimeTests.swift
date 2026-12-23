// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import XCTest
@testable import MacGlanzRuntime

/// SPEC-024 REQ-SOL-01: the one engine graph, on real files in a temporary folder. Every clean here
/// is a dry run, so nothing reaches the Trash.
final class RuntimeTests: XCTestCase {
    private var root = URL.temporaryDirectory
    private var home: URL { root.appending(component: "home", directoryHint: .isDirectory) }
    private var support: URL { root.appending(component: "support", directoryHint: .isDirectory) }
    private var managedFile: URL { root.appending(component: "managed.json", directoryHint: .notDirectory) }

    override func setUpWithError() throws {
        root = URL.temporaryDirectory.resolvingSymlinksInPath()
            .appending(component: "runtime-\(UUID().uuidString)", directoryHint: .isDirectory)
        for folder in [home, support] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: root)
    }

    private func write(_ text: String, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    private func engine(rules: Engine.RuleLoading = .perRequest, auditRetention: TimeInterval? = nil) -> Engine {
        Engine(environment: RuntimeEnvironment(
            homeDirectory: home, supportDirectory: support, managedConfigFile: managedFile,
            ruleLoading: rules, auditRetention: auditRetention
        ))
    }

    /// A plugin rule over two files, one of which the admin ignores.
    private func addPluginAndFiles() throws {
        try write("x", to: home.appending(path: "Junk/keep/a.log"))
        try write("x", to: home.appending(path: "Junk/b.log"))
        try write(
            #"{"rules":[{"id":"test.junk","summary":"Test","safety":"safe","rootPath":"~/Junk","pattern":"**"}]}"#,
            to: home.appending(path: "Library/Application Support/\(AppConstants.bundleID)/rules.d/test.json")
        )
    }

    private func scannedNames(_ engine: Engine) async throws -> [String] {
        let scanner = try XCTUnwrap(engine.catalog.scanner(for: "junk", root: home))
        let report = await scanner.scan(ScanContext(roots: [home]))
        return report.items.filter { $0.ruleID == "test.junk" }.map { $0.path.lastPathComponent }.sorted()
    }

    func testPluginRulesReachScansAndPolicy() async throws {
        try addPluginAndFiles()
        for loading in [Engine.RuleLoading.once, .perRequest] {
            let engine = engine(rules: loading)
            let names = try await scannedNames(engine)
            XCTAssertEqual(names, ["b.log", "keep"])
            XCTAssertTrue(engine.smartScanRules().all.contains { $0.id == "test.junk" })
        }
        XCTAssertEqual(engine(rules: .once).loadedRules?.plugins.count, 1)
        XCTAssertNil(engine().loadedRules)
    }

    func testManagedIgnorePathsReachScannersAndCleaner() async throws {
        try addPluginAndFiles()
        try write(#"{"ignorePaths":["~/Junk/keep"]}"#, to: managedFile)
        let engine = engine()

        let names = try await scannedNames(engine)
        XCTAssertEqual(names, ["b.log"])

        let kept = ScanItem(path: home.appending(path: "Junk/keep/a.log"), size: 1, category: .systemJunk)
        var reasons: [SkipReason?] = []
        for await event in engine.cleaner.clean([kept], confirmed: true, dryRun: true, actor: .user) {
            if case .finished(let operation, _) = event { reasons = operation.results.map(\.skipReason) }
        }
        XCTAssertEqual(reasons, [.ignored])
    }

    func testManagedDryRunReachesTheCleaner() async throws {
        try write("x", to: home.appending(path: "Junk/b.log"))
        try write(#"{"dryRun":true}"#, to: managedFile)
        let engine = engine()
        XCTAssertTrue(engine.restrictions.forceDryRun)

        let item = ScanItem(path: home.appending(path: "Junk/b.log"), size: 1, category: .systemJunk)
        var dryRun: Bool?
        for await event in engine.cleaner.clean([item], confirmed: true, dryRun: false, actor: .user) {
            if case .finished(let operation, _) = event { dryRun = operation.dryRun }
        }

        XCTAssertEqual(dryRun, true)
        XCTAssertTrue(FileManager.default.fileExists(atPath: item.path.path(percentEncoded: false)))
    }

    func testStoresLiveInTheSupportFolderAndABrokenManagedFileIsReported() async throws {
        try write("not json", to: managedFile)
        let engine = engine(auditRetention: 60)

        XCTAssertNotNil(engine.managedWarning)
        XCTAssertNil(engine.managed)
        engine.audit.append(AuditEvent(time: Date(), type: .scanStarted, actor: .user))
        try engine.ignore.add(path: home.appending(path: "Junk"))
        let names = try FileManager.default.contentsOfDirectory(atPath: support.path(percentEncoded: false))
        XCTAssertEqual(names.sorted(), ["audit.jsonl", "ignore.json"])
    }
}
