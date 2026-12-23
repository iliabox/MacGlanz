// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import MacGlanzScan
import MacGlanzSystem
import Synchronization
import TestingUtilities
import XCTest

/// SPEC-011 REQ-CLI-02 and SPEC-003: one place builds every scan module, for the app and `macglanz-cli`.
final class ScanModuleCatalogTests: XCTestCase {
    private let home = URL(filePath: "/Users/test", directoryHint: .isDirectory)
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func catalog(_ fileSystem: MockFileStore) -> ScanModuleCatalog {
        ScanModuleCatalog(
            fileSystem: fileSystem, ignore: IgnoreList(), homeDirectory: home, clock: MockClock(now), workerLimit: 4,
            loadRules: { home in
                RuleSet(rules: [try PathRule(
                    id: "test.cache", summary: "cache", safety: .safe, rootPath: "~/Library/Caches", pattern: "**",
                    homeDirectory: home
                )])
            }, openFiles: NoOpenFileChecking()
        )
    }

    private func scannedPaths(_ scanner: any Scanning) async -> [String] {
        await scanner.scan(ScanContext()).items.map { PathMath.path(of: $0.path) }.sorted()
    }

    func testListsTheModules() {
        XCTAssertEqual(catalog(MockFileStore()).moduleNames, ["junk", "large-old-files", "tmp", "smart-scan"])
    }

    func testTheDefaultsScanEverythingOnceAndPlanOnlyJunk() {
        let catalog = catalog(MockFileStore())
        XCTAssertEqual(catalog.defaultScanModules, ["smart-scan"])
        XCTAssertEqual(catalog.defaultPlanModules, ["junk"], "never large-old-files: those are the person's own")
    }

    func testUnknownModuleHasNoScanner() throws {
        XCTAssertNil(try catalog(MockFileStore()).scanner(for: "nope", root: nil))
    }

    /// SPEC-021: the `tmp` module scans the tmp roots; the junk module does not double-report them.
    func testTmpModuleScansTheTmpRootsOnly() async throws {
        let fileSystem = MockFileStore()
        fileSystem.addFile("/tmp/a", size: 100, modifiedAt: now.addingTimeInterval(-7200))
        fileSystem.addFile("/Users/test/Library/Caches/app/blob", size: 10)
        let tmpRules = RuleSet(rules: [try PathRule(
            id: "tmp.private-tmp", summary: "t", safety: .caution, rootPath: "/private/tmp", pattern: "**",
            homeDirectory: home
        )])
        let catalog = ScanModuleCatalog(
            fileSystem: fileSystem, ignore: IgnoreList(), homeDirectory: home, clock: MockClock(now), workerLimit: 4,
            loadRules: { _ in tmpRules }, openFiles: NoOpenFileChecking()
        )

        let scanner = try XCTUnwrap(try catalog.scanner(for: "tmp", root: nil))

        XCTAssertEqual(scanner.name, "tmp")
        let paths = await scannedPaths(scanner)
        XCTAssertEqual(paths, ["/tmp/a"])
    }

    /// SPEC-022 REQ-SEC-01: a root only narrows the report; the rules stay the real home's.
    func testJunkRootOnlyNarrowsTheReportAndNeverMovesTheRules() async throws {
        let fileSystem = MockFileStore()
        fileSystem.addFile("/Users/test/Library/Caches/app/blob", size: 10)
        fileSystem.addFile("/Users/test/Library/Caches/other/blob", size: 20)
        fileSystem.addFile("/Volumes/Old/Users/bob/Library/Caches/app/blob", size: 30)

        let atHome = try XCTUnwrap(try catalog(fileSystem).scanner(for: "junk", root: nil))
        let narrowed = try XCTUnwrap(try catalog(fileSystem).scanner(
            for: "junk", root: URL(filePath: "/Users/test/Library/Caches/app", directoryHint: .isDirectory)
        ))
        let otherHome = try XCTUnwrap(try catalog(fileSystem).scanner(
            for: "junk", root: URL(filePath: "/Volumes/Old/Users/bob", directoryHint: .isDirectory)
        ))

        XCTAssertEqual(atHome.name, "junk")
        let atHomePaths = await scannedPaths(atHome)
        XCTAssertEqual(atHomePaths, ["/Users/test/Library/Caches/app", "/Users/test/Library/Caches/other"])
        let narrowedPaths = await scannedPaths(narrowed)
        XCTAssertEqual(narrowedPaths, ["/Users/test/Library/Caches/app"])
        let otherPaths = await scannedPaths(otherHome)
        XCTAssertEqual(otherPaths, [], "the root's own Library is never read with its own rules")
    }

    func testAlert11_RootNeverLoadsRulesFromTheRoot() throws {
        let asked = Mutex<[String]>([])
        let catalog = ScanModuleCatalog(
            fileSystem: MockFileStore(), ignore: IgnoreList(), homeDirectory: home, clock: MockClock(now), workerLimit: 4,
            loadRules: { home in
                asked.withLock { $0.append(PathMath.path(of: home)) }
                return RuleSet(rules: [])
            }, openFiles: NoOpenFileChecking()
        )

        _ = try catalog.scanner(for: "junk", root: URL(filePath: "/tmp/fake-home", directoryHint: .isDirectory))
        _ = try catalog.scanner(for: "tmp", root: URL(filePath: "/tmp/fake-home", directoryHint: .isDirectory))

        XCTAssertEqual(asked.withLock { $0 }, ["/Users/test", "/Users/test"])
    }

    func testLargeFilesSkipLibraryOnlyForTheHomeFolder() async throws {
        let fileSystem = MockFileStore()
        fileSystem.addFile("/Users/test/Library/big", size: 200_000_000, modifiedAt: now)
        fileSystem.addFile("/Users/test/Movies/big", size: 200_000_000, modifiedAt: now)
        fileSystem.addFile("/Volumes/Data/Library/big", size: 200_000_000, modifiedAt: now)

        let atHome = try XCTUnwrap(try catalog(fileSystem).scanner(for: "large-old-files", root: nil))
        let atRoot = try XCTUnwrap(try catalog(fileSystem).scanner(
            for: "large-old-files", root: URL(filePath: "/Volumes/Data", directoryHint: .isDirectory)
        ))

        let atHomePaths = await scannedPaths(atHome)
        XCTAssertEqual(atHomePaths, ["/Users/test/Movies/big"])
        let atRootPaths = await scannedPaths(atRoot)
        XCTAssertEqual(atRootPaths, ["/Volumes/Data/Library/big"])
    }

    func testAppStoreLargeFilesScanOnlyTheChosenFolders() async throws {
        let fileSystem = MockFileStore()
        fileSystem.addFile("/Users/test/Movies/big", size: 200_000_000, modifiedAt: now)
        fileSystem.addFile("/Users/test/Downloads/big", size: 200_000_000, modifiedAt: now)
        let chosen = ScanModuleCatalog(
            fileSystem: fileSystem, ignore: IgnoreList(), homeDirectory: home, clock: MockClock(now), workerLimit: 4,
            loadRules: { _ in RuleSet(rules: []) }, openFiles: NoOpenFileChecking(),
            chosenRoots: { [URL(filePath: "/Users/test/Downloads", directoryHint: .isDirectory)] }
        )

        let scanner = try XCTUnwrap(try chosen.scanner(for: "large-old-files", root: nil))

        let paths = await scannedPaths(scanner)
        XCTAssertEqual(paths, ["/Users/test/Downloads/big"])
    }

    func testSmartScanRunsEveryModule() async throws {
        let fileSystem = MockFileStore()
        fileSystem.addFile("/Users/test/Library/Caches/app/blob", size: 10)
        fileSystem.addFile("/Users/test/Movies/big", size: 200_000_000, modifiedAt: now)

        let scanner = try XCTUnwrap(try catalog(fileSystem).scanner(for: "smart-scan", root: nil))

        XCTAssertEqual(scanner.name, "smart-scan")
        let scannerPaths = await scannedPaths(scanner)
        XCTAssertEqual(scannerPaths, ["/Users/test/Library/Caches/app", "/Users/test/Movies/big"])
    }

    func testBrokenRulesAreReported() {
        let broken = ScanModuleCatalog(
            fileSystem: MockFileStore(), ignore: IgnoreList(), homeDirectory: home, workerLimit: 4,
            loadRules: { _ in throw RuleError.invalidFile(source: "x.json", reason: "bad") }, openFiles: NoOpenFileChecking()
        )
        XCTAssertThrowsError(try broken.scanner(for: "junk", root: nil))
        XCTAssertNotNil(try broken.scanner(for: "large-old-files", root: nil))
    }

    /// The default `loadRules` of the full init merges the bundled rules with the plugin
    /// rules.d directories (SPEC-019): a plugin rule from the user's rules.d runs in the junk
    /// module, even when the mock store cannot serve the bundled copy.
    func testTheFullInitMergesPluginRulesIntoTheJunkModule() async throws {
        let store = MockFileStore()
        let json = #"{"rules":[{"id":"extra.cache","summary":"Extra cache","safety":"safe","rootPath":"/tmp/extracache","pattern":"**"}]}"#
        store.addFileData(
            "/Users/test/Library/Application Support/dev.aistra.macglanz/rules.d/extra.json",
            Data(json.utf8)
        )
        store.addFile("/tmp/extracache/junk.bin", size: 100)
        let full = ScanModuleCatalog(
            fileSystem: store, ignore: IgnoreList(), homeDirectory: home, clock: MockClock(now), workerLimit: 2,
            openFiles: NoOpenFileChecking()
        )

        XCTAssertEqual(full.moduleNames, ["junk", "large-old-files", "tmp", "smart-scan"])
        XCTAssertNotNil(try full.scanner(for: "large-old-files", root: nil))
        let scanner = try XCTUnwrap(try full.scanner(for: "junk", root: nil))
        let paths = await scannedPaths(scanner)
        XCTAssertEqual(paths, ["/tmp/extracache/junk.bin"])
    }

    /// The default `loadRules` really loads the bundled rules when the file system can serve them.
    func testTheFullInitLoadsTheBundledRulesForTheJunkModule() throws {
        let full = ScanModuleCatalog(
            fileSystem: FileManagerFileSystem(), ignore: IgnoreList(), homeDirectory: home, clock: MockClock(now), workerLimit: 2,
            openFiles: NoOpenFileChecking()
        )

        let scanner = try XCTUnwrap(try full.scanner(for: "junk", root: nil))

        XCTAssertEqual(scanner.name, "junk")
    }

    func testBundledSmartScanRulesDropTheNeverAutoRules() throws {
        let fileSystem = FileManagerFileSystem()
        let all = try BundledRules.load(fileSystem: fileSystem, homeDirectory: home)

        let smart = try ScanModuleCatalog.bundledSmartScanRules(fileSystem: fileSystem, homeDirectory: home)

        XCTAssertFalse(smart.all.isEmpty)
        XCTAssertTrue(smart.all.allSatisfy { $0.safety != .neverAuto })
        XCTAssertEqual(smart.all, all.all.filter { $0.safety != .neverAuto })
    }
}
