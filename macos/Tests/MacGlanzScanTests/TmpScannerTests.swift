// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import MacGlanzScan
import MacGlanzSystem
import TestingUtilities
import XCTest

/// SPEC-021: the temporary-files scanner — bounded walk of the tmp roots, one lsof pass,
/// in-use and recency classification, FDA warning. Fakes only: mock file tree, stub checker.
final class TmpScannerTests: XCTestCase {
    private let home = URL(filePath: "/Users/test", directoryHint: .isDirectory)
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private static let tmpRulesJSON = Data((
        #"{"rules":["# +
            #"{"id":"tmp.private-tmp","summary":"t","safety":"caution","rootPath":"/private/tmp","pattern":"**"},"# +
            #"{"id":"tmp.var-tmp","summary":"t","safety":"caution","rootPath":"/private/var/tmp","pattern":"**"},"# +
            #"{"id":"tmp.var-folders","summary":"t","safety":"caution","rootPath":"/private/var/folders","pattern":"**"}"# +
            #"]}"#
    ).utf8)

    private func rules() throws -> RuleSet {
        try RuleSet(json: Self.tmpRulesJSON, homeDirectory: home)
    }

    private func scanner(
        _ fileSystem: MockFileStore,
        checker: StubOpenFileChecker = StubOpenFileChecker(),
        ignore: any IgnoreListProviding = IgnoreList(),
        limits: TmpScanLimits = .standard
    ) throws -> TmpScanner {
        TmpScanner(
            fileSystem: fileSystem, rules: try rules(), ignore: ignore, homeDirectory: home,
            clock: MockClock(now), checker: checker, limits: limits
        )
    }

    private func scan(_ scanner: some Scanning, minSize: Int64 = 0) async -> ScanReport {
        await scanner.scan(ScanContext(minSize: minSize))
    }

    func testFindsCleanableFilesUnderAllThreeRootsWithTheirRuleIDs() async throws {
        let fileSystem = MockFileStore()
        fileSystem.addFile("/tmp/a", size: 100, modifiedAt: now.addingTimeInterval(-7200))
        fileSystem.addFile("/var/tmp/b", size: 200, modifiedAt: now.addingTimeInterval(-7200))
        fileSystem.addFile("/var/folders/xx/c", size: 300, modifiedAt: now.addingTimeInterval(-7200))
        let checker = StubOpenFileChecker()

        let report = await scan(try scanner(fileSystem, checker: checker))

        XCTAssertEqual(report.module, "tmp")
        XCTAssertEqual(report.items.map(\.ruleID), ["tmp.private-tmp", "tmp.var-tmp", "tmp.var-folders"])
        XCTAssertTrue(report.items.allSatisfy { $0.category == .systemJunk && $0.skipReason == nil })
        XCTAssertEqual(report.items.map(\.size).reduce(0, +), 600)
        XCTAssertEqual(checker.calls, 1, "exactly one lsof pass per scan (REQ-TMP-03)")
        XCTAssertTrue(report.warnings.isEmpty)
    }

    func testASharedFilePromisesOnlyWhatRemovalFrees() async throws {
        let fileSystem = MockFileStore()
        fileSystem.addFile("/tmp/a", size: 100, modifiedAt: now.addingTimeInterval(-7200))
        fileSystem.setFreeableLimit("/tmp/a", 0)

        let report = await scan(try scanner(fileSystem))

        XCTAssertEqual(report.items.map(\.size), [0])
        XCTAssertEqual(report.items.map(\.sizeOnDisk), [100])
        XCTAssertEqual(report.totalBytes, 0)
    }

    func testInUseFilesAreReportedWithSkipReasonAndNeverCleanable() async throws {
        let fileSystem = MockFileStore()
        fileSystem.addFile("/tmp/lock", size: 100, modifiedAt: now.addingTimeInterval(-7200))
        fileSystem.addFile("/tmp/free", size: 50, modifiedAt: now.addingTimeInterval(-7200))
        let checker = StubOpenFileChecker(paths: ["/tmp/lock"])

        let report = await scan(try scanner(fileSystem, checker: checker))

        let lock = try XCTUnwrap(report.items.first { $0.ruleID == "tmp.private-tmp" && $0.size == 100 })
        XCTAssertEqual(lock.skipReason, .inUse)
        XCTAssertEqual(lock.path, URL(filePath: "/tmp/lock"))
        let free = try XCTUnwrap(report.items.first { $0.size == 50 })
        XCTAssertNil(free.skipReason)
    }

    func testRecentlyModifiedFilesAreSkipped() async throws {
        let fileSystem = MockFileStore()
        fileSystem.addFile("/tmp/fresh", size: 100, modifiedAt: now.addingTimeInterval(-1800))
        fileSystem.addFile("/tmp/old", size: 100, modifiedAt: now.addingTimeInterval(-7200))

        let report = await scan(try scanner(fileSystem))

        XCTAssertEqual(report.items.first { $0.path.lastPathComponent == "fresh" }?.skipReason, .recentlyModified)
        XCTAssertNil(report.items.first { $0.path.lastPathComponent == "old" }?.skipReason)
    }

    func testUnreadableVarFoldersWarnsAboutFullDiskAccessAndStillScansTmp() async throws {
        let fileSystem = MockFileStore()
        fileSystem.addUnreadableDirectory("/var/folders")
        fileSystem.addFile("/tmp/a", size: 100, modifiedAt: now.addingTimeInterval(-7200))

        let report = await scan(try scanner(fileSystem))

        XCTAssertTrue(report.warnings.contains { $0.contains("Full Disk Access") }, "\(report.warnings)")
        XCTAssertEqual(report.items.map(\.ruleID), ["tmp.private-tmp"])
    }

    func testADeepFolderIsSkippedAndTheRestIsStillScanned() async throws {
        let fileSystem = MockFileStore()
        fileSystem.addFile("/tmp/d1/d2/d3/d4/d5/d6/d7/deep", size: 100, modifiedAt: now.addingTimeInterval(-7200))
        // Everything that comes after the deep folder: next to it, in the same root, in the next roots.
        for path in ["/tmp/d1/near", "/tmp/shallow", "/var/tmp/b", "/var/folders/xx/c"] {
            fileSystem.addFile(path, size: 100, modifiedAt: now.addingTimeInterval(-7200))
        }

        let report = await scan(try scanner(fileSystem, limits: TmpScanLimits(maxDepth: 3, maxEntries: 1000)))

        XCTAssertEqual(Set(report.items.map(\.path.lastPathComponent)), ["near", "shallow", "b", "c"])
        XCTAssertEqual(report.warnings, ["Skipped 1 temporary folders nested deeper than 3 levels"])
    }

    func testEntryLimitTruncatesTheWalk() async throws {
        let fileSystem = MockFileStore()
        for index in 0..<10 {
            fileSystem.addFile("/tmp/f\(index)", size: 100, modifiedAt: now.addingTimeInterval(-7200))
        }

        let report = await scan(try scanner(fileSystem, limits: TmpScanLimits(maxDepth: 6, maxEntries: 3)))

        XCTAssertEqual(report.items.count, 3)
        XCTAssertTrue(report.warnings.contains { $0.contains("limits") })
    }

    func testSymlinksZeroByteFilesAndIgnoredPathsAreNeverReported() async throws {
        let fileSystem = MockFileStore()
        fileSystem.addFile("/tmp/real", size: 100, modifiedAt: now.addingTimeInterval(-7200))
        fileSystem.addFile("/tmp/empty", size: 0, modifiedAt: now.addingTimeInterval(-7200))
        fileSystem.addSymbolicLink("/tmp/link")
        let ignore = InMemoryIgnoreListStore()
        try ignore.add(path: URL(filePath: "/tmp/ignored"))
        fileSystem.addFile("/tmp/ignored", size: 100, modifiedAt: now.addingTimeInterval(-7200))

        let report = await scan(try scanner(fileSystem, ignore: ignore))

        XCTAssertEqual(report.items.map(\.path.lastPathComponent), ["real"])
    }

    func testLsofFailureFallsBackToTheRecencyRuleWithAWarning() async throws {
        let fileSystem = MockFileStore()
        fileSystem.addFile("/tmp/old", size: 100, modifiedAt: now.addingTimeInterval(-7200))
        fileSystem.addFile("/tmp/fresh", size: 100, modifiedAt: now.addingTimeInterval(-60))
        let checker = StubOpenFileChecker()
        checker.failWith(CocoaError(.fileReadUnknown))

        let report = await scan(try scanner(fileSystem, checker: checker))

        XCTAssertTrue(report.warnings.contains { $0.contains("Could not list open files") })
        XCTAssertEqual(report.items.first { $0.path.lastPathComponent == "old" }?.skipReason, nil)
        XCTAssertEqual(report.items.first { $0.path.lastPathComponent == "fresh" }?.skipReason, .recentlyModified)
    }

    func testMinSizeIsRespected() async throws {
        let fileSystem = MockFileStore()
        fileSystem.addFile("/tmp/small", size: 10, modifiedAt: now.addingTimeInterval(-7200))
        fileSystem.addFile("/tmp/big", size: 1000, modifiedAt: now.addingTimeInterval(-7200))

        let report = await scan(try scanner(fileSystem), minSize: 100)

        XCTAssertEqual(report.items.map(\.path.lastPathComponent), ["big"])
    }

    func testSymlinkedRootIsRefused() async throws {
        let base = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        let target = base.appending(path: "Documents", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        try Data(count: 10).write(to: target.appending(path: "mine.txt"))
        let link = base.appending(path: "tmp-link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        defer { try? FileManager.default.removeItem(at: base) }
        let rules = try RuleSet(json: Data((
            #"{"rules":[{"id":"tmp.link","summary":"t","safety":"caution","rootPath":"\#(PathMath.path(of: link))","pattern":"**"}]}"#
        ).utf8), homeDirectory: home)
        let scanner = TmpScanner(
            fileSystem: FileManagerFileSystem(), rules: rules, ignore: IgnoreList(), homeDirectory: home,
            clock: MockClock(now), checker: StubOpenFileChecker()
        )

        let report = await scan(scanner)

        XCTAssertEqual(report.items, [])
        XCTAssertTrue(report.warnings.contains { $0.contains("symbolic link") }, "\(report.warnings)")
    }
}
