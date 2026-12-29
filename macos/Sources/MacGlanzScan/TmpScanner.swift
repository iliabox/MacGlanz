// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// Bounds for the temporary-area walk (SPEC-021 REQ-TMP-02): depth, visited entries, recency.
/// A folder below `maxDepth` is skipped on its own; `maxEntries` stops the whole walk.
public struct TmpScanLimits: Sendable, Equatable {
    public let maxDepth: Int
    public let maxEntries: Int
    public let recentInterval: TimeInterval

    public init(maxDepth: Int = 6, maxEntries: Int = 200_000, recentInterval: TimeInterval = RuleSet.tmpRecentInterval) {
        self.maxDepth = maxDepth
        self.maxEntries = maxEntries
        self.recentInterval = recentInterval
    }

    public static let standard = TmpScanLimits()
}

/// The temporary-files scanner (SPEC-021): walks the tmp rules' roots file by file, bounded, and
/// classifies every candidate against ONE lsof pass (REQ-TMP-03, O(1) set lookups — per-file
/// lsof/fuser is forbidden) and the 1-hour recency rule (REQ-TMP-04). In-use and recent files
/// are reported with their skip reason and never offered; the roots and all folders are never
/// items. Read-only (REQ-SCN-06); without Full Disk Access a /private/var root is skipped with
/// a warning while /private/tmp is still scanned (REQ-TMP-09).
public final class TmpScanner: Scanning {
    public let name = "tmp"

    private let fileSystem: any FileAttributesReading & DirectoryListing & FileIdentityReading
    private let rules: RuleSet
    private let ignoreSource: any IgnoreListProviding
    /// Read on every use, so a path the user ignores counts from the next scan (REQ-SAF-03).
    private var ignore: IgnoreList { ignoreSource.current }
    private let homeDirectory: URL
    private let clock: any Clock
    private let checker: any OpenFileChecking
    private let limits: TmpScanLimits

    public init(
        fileSystem: any FileAttributesReading & DirectoryListing & FileIdentityReading,
        rules: RuleSet,
        ignore: any IgnoreListProviding,
        homeDirectory: URL,
        clock: any Clock = SystemClock(),
        checker: any OpenFileChecking,
        limits: TmpScanLimits = .standard
    ) {
        self.fileSystem = fileSystem
        self.rules = rules
        self.ignoreSource = ignore
        self.homeDirectory = homeDirectory
        self.clock = clock
        self.checker = checker
        self.limits = limits
    }

    public func scan(_ context: ScanContext, progress: @escaping @Sendable (Double) -> Void) async -> ScanReport {
        let startedAt = clock.now()
        let inUse: Set<String>
        var warnings: [String] = []
        do {
            // ONE lsof pass for the whole scan (REQ-TMP-03); a failure falls back to the
            // recency rule only and never blocks the scan (§6).
            inUse = Set(try await checker.inUsePaths())
        } catch {
            inUse = []
            warnings.append("Could not list open files (\(String(describing: error))); only the recency rule applies")
        }
        var state = WalkState(
            minSize: context.minSize, inUse: Set(inUse.map(Self.normalize)),
            checker: ProtectedPaths.Checker(homeDirectory: homeDirectory)
        )
        let roots = rules.all
        for (offset, rule) in roots.enumerated() {
            if Task.isCancelled { break }
            if ignoreSource.current.isIgnoredResolving(path: rule.root) {
                state.warnings.append("Skipped rule \(rule.id): its folder is ignored")
            } else if let warning = fileSystem.symlinkedRootWarning(rule.root, ruleID: rule.id) {
                state.warnings.append(warning)
            } else {
                walk(WalkLocation(root: rule.root), rule: rule, depth: 0, state: &state)
            }
            progress(Double(offset + 1) / Double(max(roots.count, 1)))
        }
        if state.truncated {
            warnings.append("Temporary scan stopped at its limits (\(limits.maxEntries) entries)")
        }
        if state.tooDeep > 0 {
            warnings.append("Skipped \(state.tooDeep) temporary folders nested deeper than \(limits.maxDepth) levels")
        }
        warnings.append(contentsOf: state.warnings)
        return ScanReport(module: name, items: state.items, startedAt: startedAt, finishedAt: clock.now(), warnings: warnings)
    }

    private struct WalkState {
        let minSize: Int64
        let inUse: Set<String>
        let checker: ProtectedPaths.Checker
        var items: [ScanItem] = []
        var warnings: [String] = []
        var entries = 0
        var truncated = false
        var tooDeep = 0
        var visited: Set<String> = []
    }

    private func walk(_ directory: WalkLocation, rule: PathRule, depth: Int, state: inout WalkState) {
        guard !Task.isCancelled, !state.truncated else { return }
        if depth >= limits.maxDepth {
            state.tooDeep += 1
            return
        }
        // Visited-set guard: even a file system that resolves links cannot loop (SPEC-001).
        guard state.visited.insert(directory.path).inserted else { return }
        let children: [URL]
        do {
            children = try fileSystem.contentsOfDirectory(at: directory.url)
        } catch MacGlanzError.permissionDenied {
            state.warnings.append("Full Disk Access is needed to read \(PathMath.path(of: directory.url)); it was skipped")
            return
        } catch MacGlanzError.notFound {
            return
        } catch {
            state.warnings.append("Could not read \(PathMath.path(of: directory.url)): \(String(describing: error))")
            return
        }
        for child in children {
            state.entries += 1
            if state.entries > limits.maxEntries {
                state.truncated = true
                return
            }
            visit(directory.entry(child), rule: rule, depth: depth + 1, state: &state)
        }
    }

    private func visit(_ location: WalkLocation, rule: PathRule, depth: Int, state: inout WalkState) {
        let path = location.url
        guard !state.checker.isProtected(location),
              !ignore.isIgnored(standardizedPath: location.path),
              let attributes = try? fileSystem.attributes(of: path)
        else { return }
        switch attributes.kind {
        case .file:
            classify(location, attributes: attributes, rule: rule, state: &state)
        case .directory:
            walk(location, rule: rule, depth: depth, state: &state)
        case .symbolicLink, .other:
            return
        }
    }

    /// A file is cleanable unless it is open (`.inUse`) or was modified within the last hour
    /// (`.recentlyModified`); both are still reported, with the reason, so Review can show them.
    private func classify(_ location: WalkLocation, attributes: FileAttributes, rule: PathRule, state: inout WalkState) {
        guard attributes.size > 0, attributes.size >= state.minSize else { return }
        let path = location.url
        let skipReason = skipReason(for: location.path, attributes: attributes, state: state)
        let item = ScanItem(
            path: path, size: attributes.freeable, category: .systemJunk, ruleID: rule.id,
            discoveredAt: clock.now(), modifiedAt: attributes.modifiedAt, skipReason: skipReason,
            fileID: fileSystem.identityOrNil(of: path), diskSize: attributes.size
        )
        guard !ignore.isIgnored(item) else { return }
        state.items.append(item)
    }

    private func skipReason(for path: String, attributes: FileAttributes, state: WalkState) -> SkipReason? {
        if state.inUse.contains(path) { return .inUse }
        if let modifiedAt = attributes.modifiedAt,
           clock.now().timeIntervalSince(modifiedAt) < limits.recentInterval {
            return .recentlyModified
        }
        return nil
    }

    private static func normalize(_ path: String) -> String {
        PathMath.path(of: URL(filePath: path).standardizedFileURL)
    }
}
