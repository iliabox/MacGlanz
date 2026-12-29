// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import MacGlanzScan
import MacGlanzSystem
import Synchronization
import TestingUtilities
import XCTest

/// SPEC-004 REQ-JNK-01/03 on an in-memory file tree: no real file is read.
final class JunkScannerTests: XCTestCase {
    private let home = URL(filePath: "/Users/test", directoryHint: .isDirectory)

    private func rule(_ id: String, root: String, pattern: String = "**") throws -> PathRule {
        try PathRule(id: id, summary: id, safety: .safe, rootPath: root, pattern: pattern, homeDirectory: home)
    }

    private func scan(
        _ fileSystem: MockFileStore, _ rules: [PathRule], ignore: IgnoreList = IgnoreList(),
        context: ScanContext = ScanContext()
    ) async -> ScanReport {
        let scanner = JunkScanner(
            fileSystem: fileSystem, rules: RuleSet(rules: rules), index: DiskIndex(fileSystem: fileSystem),
            ignore: ignore, homeDirectory: home
        )
        return await scanner.scan(context)
    }

    private func paths(_ report: ScanReport) -> [String] {
        report.items.map { PathMath.path(of: $0.path) }.sorted()
    }

    func testFindsOnlyFilesMatchingRules() async throws {
        let fileSystem = MockFileStore()
        fileSystem.addFile("/Users/test/Library/Caches/com.example.app/blob", size: 2048)
        fileSystem.addFile("/Users/test/Library/Caches/com.example.other/blob", size: 4096)
        let rules = [try rule("example.cache", root: "~/Library/Caches", pattern: "com.example.app/**")]

        let report = await scan(fileSystem, rules)

        XCTAssertEqual(paths(report), ["/Users/test/Library/Caches/com.example.app"])
        XCTAssertEqual(report.items.first?.size, 2048)
        XCTAssertEqual(report.items.first?.ruleID, "example.cache")
        XCTAssertEqual(report.items.first?.category, .systemJunk)
        XCTAssertEqual(report.totalBytes, 2048)
    }

    func testFoldersAndFilesPromiseOnlyWhatRemovalFrees() async throws {
        let fileSystem = MockFileStore()
        fileSystem.addFile("/Users/test/Library/Caches/com.example.app/own", size: 1000)
        fileSystem.addFile("/Users/test/Library/Caches/com.example.app/clone", size: 4000)
        fileSystem.setFreeableLimit("/Users/test/Library/Caches/com.example.app/clone", 300)
        fileSystem.addFile("/Users/test/Library/Logs/linked.log", size: 500)
        fileSystem.setFreeableLimit("/Users/test/Library/Logs/linked.log", 0)
        let rules = [
            try rule("caches.all", root: "~/Library/Caches"), try rule("logs.flat", root: "~/Library/Logs", pattern: "*.log")
        ]

        let report = await scan(fileSystem, rules)

        XCTAssertEqual(report.items.map(\.size), [1300, 0])
        XCTAssertEqual(report.items.map(\.diskSize), [5000, 500])
        XCTAssertEqual(report.totalBytes, 1300)
    }

    func testSingleFilePatternsReportFilesOneByOne() async throws {
        let fileSystem = MockFileStore()
        fileSystem.addFile("/Users/test/Library/Logs/a.log", size: 10)
        fileSystem.addFile("/Users/test/Library/Logs/sub/b.log", size: 20)
        fileSystem.addFile("/Users/test/Library/Logs/c.txt", size: 30)
        let report = await scan(fileSystem, [try rule("logs.flat", root: "~/Library/Logs", pattern: "*.log")])
        XCTAssertEqual(paths(report), ["/Users/test/Library/Logs/a.log"])
    }

    func testIgnoreListExcludesItems() async throws {
        let fileSystem = MockFileStore()
        fileSystem.addFile("/Users/test/Library/Caches/one/blob", size: 1)
        fileSystem.addFile("/Users/test/Library/Caches/two/keep/blob", size: 2)
        fileSystem.addFile("/Users/test/Library/Caches/two/other", size: 3)
        fileSystem.addFile("/Users/test/Library/Logs/x.log", size: 4)
        let rules = [try rule("caches.all", root: "~/Library/Caches"), try rule("logs.all", root: "~/Library/Logs")]
        let ignore = IgnoreList(paths: [URL(filePath: "/Users/test/Library/Caches/two/keep")], ruleIDs: ["logs.all"])

        let report = await scan(fileSystem, rules, ignore: ignore)

        XCTAssertEqual(paths(report), ["/Users/test/Library/Caches/one", "/Users/test/Library/Caches/two/other"])
    }

    func testProtectedPathsAreSkipped() async throws {
        XCTAssertThrowsError(try rule("system.caches", root: "/System/Library/Caches"), "protected roots never load")
        let fileSystem = MockFileStore()
        fileSystem.addFile("/Users/test/Library/Caches/app/blob", size: 5)
        let report = await scan(fileSystem, [try rule("caches.all", root: "~/Library/Caches")])
        XCTAssertEqual(report.items.count, 1)
        XCTAssertFalse(report.items.contains { ProtectedPaths.isProtected($0.path, homeDirectory: home) })
    }

    func testFirstMatchingRuleOwnsOverlappingFolders() async throws {
        let fileSystem = MockFileStore()
        fileSystem.addFile("/Users/test/Library/Logs/DiagnosticReports/crash.ips", size: 7)
        fileSystem.addFile("/Users/test/Library/Logs/DiagnosticReports/Retired/old.ips", size: 8)
        fileSystem.addFile("/Users/test/Library/Logs/App/app.log", size: 9)
        let rules = [
            try rule("diagnostic.reports", root: "~/Library/Logs/DiagnosticReports"),
            try rule("user.logs", root: "~/Library/Logs")
        ]

        let report = await scan(fileSystem, rules)

        func found(by ruleID: String) -> [String] {
            report.items.filter { $0.ruleID == ruleID }.map { PathMath.path(of: $0.path) }.sorted()
        }
        XCTAssertEqual(found(by: "diagnostic.reports"), [
            "/Users/test/Library/Logs/DiagnosticReports/Retired",
            "/Users/test/Library/Logs/DiagnosticReports/crash.ips"
        ])
        XCTAssertEqual(found(by: "user.logs"), ["/Users/test/Library/Logs/App"])
        XCTAssertEqual(report.totalBytes, 24, "every byte is counted once")
    }

    func testAFolderWithEveryAppsDataIsNeverReportedWhole() async throws {
        let fileSystem = MockFileStore()
        fileSystem.addFile("/Users/test/Library/Developer/Xcode/data", size: 10)
        fileSystem.addFile("/Users/test/Library/Developer/CoreSimulator/data", size: 20)

        let report = await scan(fileSystem, [try rule("developer.all", root: "~/Library/Developer")])

        XCTAssertEqual(
            Set(report.items.map { PathMath.path(of: $0.path) }),
            ["/Users/test/Library/Developer/Xcode", "/Users/test/Library/Developer/CoreSimulator"]
        )
        XCTAssertTrue(report.warnings.isEmpty)
    }

    func testMissingRootsAndEmptyFilesYieldNothingAndUnreadableFoldersWarn() async throws {
        let fileSystem = MockFileStore()
        fileSystem.addFile("/Users/test/Library/Caches/empty/zero", size: 0)
        fileSystem.addUnreadableDirectory("/Users/test/Library/Containers/locked")
        let rules = [
            try rule("missing.root", root: "~/Library/Nothing"),
            try rule("caches.all", root: "~/Library/Caches"),
            try rule("containers.all", root: "~/Library/Containers", pattern: "*/*")
        ]

        let report = await scan(fileSystem, rules)

        XCTAssertTrue(report.items.isEmpty)
        XCTAssertEqual(report.warnings.count, 1)
    }

    func testSymbolicLinksAreNeverFollowedOrReported() async throws {
        let fileSystem = MockFileStore()
        fileSystem.addSymbolicLink("/Users/test/Library/Caches/link")
        fileSystem.addFile("/Users/test/Library/Caches/real.bin", size: 3)
        let report = await scan(fileSystem, [try rule("caches.files", root: "~/Library/Caches", pattern: "*")])
        XCTAssertEqual(paths(report), ["/Users/test/Library/Caches/real.bin"])
    }

    func testReportsProgressUpToOne() async throws {
        let fileSystem = MockFileStore()
        let scanner = JunkScanner(
            fileSystem: fileSystem, rules: RuleSet(rules: [try rule("a.one", root: "/tmp/a"), try rule("a.two", root: "/tmp/b")]),
            index: DiskIndex(fileSystem: fileSystem), ignore: IgnoreList(), homeDirectory: home
        )
        let recorder = ProgressRecorder()
        _ = await scanner.scan(ScanContext()) { recorder.add($0) }
        XCTAssertEqual(recorder.values, [0.5, 1])
    }

    /// SPEC-011 REQ-CLI-02: `--min-size` leaves out smaller items.
    func testMinimumSizeLeavesOutSmallerItems() async throws {
        let fileSystem = MockFileStore()
        fileSystem.addFile("/Users/test/Library/Caches/small/blob", size: 100)
        fileSystem.addFile("/Users/test/Library/Caches/large/blob", size: 5000)
        let rules = [try rule("test.cache", root: "~/Library/Caches")]

        let report = await scan(fileSystem, rules, context: ScanContext(minSize: 1000))

        XCTAssertEqual(paths(report), ["/Users/test/Library/Caches/large"])
    }
}

/// Collects progress values from the scanner's callback.
private final class ProgressRecorder: Sendable {
    private let storage = Mutex<[Double]>([])

    func add(_ value: Double) { storage.withLock { $0.append(value) } }

    var values: [Double] { storage.withLock { $0 } }

    /// SPEC-022 REQ-SEC-02: a rule root that is a symlink is not walked, so what it points at is
    /// never reported as the rule's junk.
    func testASymlinkedRuleRootIsRefused() async throws {
        let base = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        let target = base.appending(path: "Documents/sub", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        try Data(count: 10).write(to: target.appending(path: "mine.txt"))
        let realHome = base.appending(path: "home", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: realHome.appending(path: "Library"), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: realHome.appending(path: "Library/Logs"), withDestinationURL: target)
        defer { try? FileManager.default.removeItem(at: base) }
        let fileSystem = FileManagerFileSystem()
        let scanner = JunkScanner(
            fileSystem: fileSystem,
            rules: RuleSet(rules: [try PathRule(
                id: "user.logs", summary: "logs", safety: .safe, rootPath: "~/Library/Logs", pattern: "**", homeDirectory: realHome
            )]),
            index: DiskIndex(fileSystem: fileSystem), ignore: IgnoreList(), homeDirectory: realHome
        )

        let report = await scanner.scan(ScanContext())

        XCTAssertEqual(report.items, [])
        XCTAssertTrue(report.warnings.contains { $0.contains("symbolic link") }, "\(report.warnings)")
    }

    /// SPEC-022 REQ-SEC-10: an ignored path named through a symbolic link still protects the real place.
    func testIgnoredViaSymlinkIsNotReported() async throws {
        let base = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        let realHome = base.appending(path: "home", directoryHint: .isDirectory)
        let caches = realHome.appending(path: "Library/Caches", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: caches.appending(path: "kept"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: caches.appending(path: "other"), withIntermediateDirectories: true)
        try Data(count: 100).write(to: caches.appending(path: "kept/blob"))
        try Data(count: 100).write(to: caches.appending(path: "other/blob"))
        let alias = base.appending(path: "alias")
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: caches.appending(path: "kept"))
        defer { try? FileManager.default.removeItem(at: base) }
        let fileSystem = FileManagerFileSystem()
        let scanner = JunkScanner(
            fileSystem: fileSystem,
            rules: RuleSet(rules: [try PathRule(
                id: "user.cache", summary: "cache", safety: .safe, rootPath: "~/Library/Caches", pattern: "**/blob",
                homeDirectory: realHome
            )]),
            index: DiskIndex(fileSystem: fileSystem), ignore: IgnoreList(paths: [alias]), homeDirectory: realHome
        )

        let report = await scanner.scan(ScanContext())

        let found = report.items.map { $0.path.lastPathComponent + "/" + $0.path.deletingLastPathComponent().lastPathComponent }
        XCTAssertEqual(found.sorted(), ["blob/other"], "kept/blob is ignored through the alias: \(found)")
    }
}
