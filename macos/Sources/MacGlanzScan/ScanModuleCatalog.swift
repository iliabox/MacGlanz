// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// Every scan module, built the same way for the app and for `macglanz-cli` (SPEC-011 §5: no duplicated logic).
public struct ScanModuleCatalog: ScanModuleProviding {
    public static let junk = "junk"
    public static let largeOldFiles = "large-old-files"
    public static let tmp = "tmp"
    public static let smartScan = "smart-scan"

    private let fileSystem: any FileSystemProviding
    private let ignore: any IgnoreListProviding
    private let homeDirectory: URL
    private let clock: any Clock
    private let workerLimit: Int
    private let loadRules: @Sendable (URL) throws -> RuleSet
    private let diskIndex: any DiskIndexing
    /// SPEC-021: the one lsof pass behind in-use detection; nil in previews means none.
    private let openFiles: any OpenFileChecking
    /// The App Store edition scans only the folders the person chose; nil means the home folder.
    private let chosenRoots: (@Sendable () -> [URL])?

    /// `loadRules` reads the junk rules for a home folder; the default is the bundled rules
    /// merged with the plugin directories (SPEC-019), so plugin rules run in scans too.
    /// `diskIndex` defaults to `DiskIndex`.
    public init(
        fileSystem: any FileSystemProviding,
        ignore: any IgnoreListProviding,
        homeDirectory: URL,
        clock: any Clock = SystemClock(),
        workerLimit: Int,
        loadRules: (@Sendable (URL) throws -> RuleSet)? = nil,
        diskIndex: (any DiskIndexing)? = nil,
        audit: (any AuditLogging)? = nil,
        openFiles: (any OpenFileChecking)? = nil,
        chosenRoots: (@Sendable () -> [URL])? = nil
    ) {
        self.chosenRoots = chosenRoots
        self.fileSystem = fileSystem
        self.ignore = ignore
        self.homeDirectory = homeDirectory
        self.clock = clock
        self.workerLimit = workerLimit
        self.loadRules = loadRules ?? { home in
            AppRules.loadAll(fileSystem: fileSystem, homeDirectory: home, audit: audit, clock: clock)
                .ruleSet.smartScanRules()
        }
        self.diskIndex = diskIndex ?? DiskIndex(fileSystem: fileSystem)
        self.openFiles = openFiles ?? NoOpenFileChecking()
    }

    public static func bundledSmartScanRules(fileSystem: any FileSystemProviding, homeDirectory: URL) throws -> RuleSet {
        try BundledRules.load(fileSystem: fileSystem, homeDirectory: homeDirectory).smartScanRules()
    }

    public var moduleNames: [String] { [Self.junk, Self.largeOldFiles, Self.tmp, Self.smartScan] }
    public var defaultScanModules: [String] { [Self.smartScan] }
    /// Not `tmp` either: it lists file by file, and its thousands of entries would bury the rest.
    public var defaultPlanModules: [String] { [Self.junk] }

    public func scanner(for module: String, root: URL?) throws -> (any Scanning)? {
        switch module {
        case Self.junk: try junkScanner(root: root)
        case Self.largeOldFiles: largeOldFilesScanner(root: root)
        case Self.tmp: try tmpScanner(root: root)
        // Smart Scan runs every module through one engine (SPEC-003); more modules join this list.
        case Self.smartScan:
            ScanEngine(
                scanners: [try junkScanner(root: root), largeOldFilesScanner(root: root), try tmpScanner(root: root)],
                workerLimit: workerLimit
            )
        default: nil
        }
    }

    /// The rules are always the real home's (SPEC-022 REQ-SEC-01): a `root` only narrows the report to
    /// what lies under it, and can never bring its own rules or plugin rules.
    /// The tmp rules are excluded here: `TmpScanner` scans those roots itself, file by file,
    /// with in-use detection (SPEC-021) — the ordinary junk scan must not double-report them.
    private func junkScanner(root: URL?) throws -> any Scanning {
        let scanner = JunkScanner(
            fileSystem: fileSystem, rules: try loadRules(homeDirectory).excludingTmpRules(), index: diskIndex,
            ignore: ignore, homeDirectory: homeDirectory
        )
        guard let root else { return scanner }
        return RootFilteredScanner(inner: scanner, root: root)
    }

    /// SPEC-021: the temporary-files module over the tmp rules' roots. Those roots are absolute and
    /// belong to the system, so a `root` does not change them.
    private func tmpScanner(root: URL?) throws -> TmpScanner {
        TmpScanner(
            fileSystem: fileSystem, rules: try loadRules(homeDirectory).tmpRules(), ignore: ignore,
            homeDirectory: homeDirectory, clock: clock, checker: openFiles
        )
    }

    /// Owner decision (SPEC-005): the whole home folder except ~/Library; a given root is scanned whole.
    private func largeOldFilesScanner(root: URL?) -> LargeOldFilesScanner {
        let chosen = root == nil ? chosenRoots?() : nil
        let excluded = root == nil && chosen == nil ? [homeDirectory.appending(component: "Library", directoryHint: .isDirectory)] : []
        return LargeOldFilesScanner(
            fileSystem: fileSystem, index: diskIndex, roots: root.map { [$0] } ?? chosen ?? [homeDirectory],
            excluding: excluded, ignore: ignore, homeDirectory: homeDirectory, clock: clock
        )
    }
}
