// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// Finds junk with JSON rules (SPEC-004 REQ-JNK-01). Read-only: it never writes (REQ-SCN-06).
///
/// For each rule it walks the rule's root (depth ≤ 12). A file is reported when the rule is
/// the first one matching it (REQ-RUL-05). A folder the rule matches as a whole (pattern
/// `**` or `prefix/**`) is reported as one item with its total size, so cleaning moves one
/// folder to the Trash instead of thousands of files. Protected and ignored paths are never
/// reported (REQ-JNK-03), and zero-byte items are left out.
public final class JunkScanner: Scanning {
    public static let maxDepth = 12
    public let name = "junk"

    private let fileSystem: any FileAttributesReading & DirectoryListing & FileIdentityReading
    private let rules: RuleSet
    private let index: any DiskIndexing
    private let ignoreSource: any IgnoreListProviding
    /// Read on every use, so a path the user ignores counts from the next scan or clean (REQ-SAF-03).
    private var ignore: IgnoreList { ignoreSource.current }
    private let homeDirectory: URL
    private let clock: any Clock

    public init(
        fileSystem: any FileAttributesReading & DirectoryListing & FileIdentityReading,
        rules: RuleSet,
        index: any DiskIndexing,
        ignore: any IgnoreListProviding,
        homeDirectory: URL,
        clock: any Clock = SystemClock()
    ) {
        self.fileSystem = fileSystem
        self.rules = rules
        self.index = index
        self.ignoreSource = ignore
        self.homeDirectory = homeDirectory
        self.clock = clock
    }

    public func scan(_ context: ScanContext, progress: @escaping @Sendable (Double) -> Void) async -> ScanReport {
        let startedAt = clock.now()
        var found = Findings(minSize: context.minSize)
        let total = Double(max(rules.all.count, 1))
        for (offset, rule) in rules.all.enumerated() {
            if Task.isCancelled { break }
            if ignore.ruleIDs.contains(rule.id) || !canEnter(rule.root) || ignore.isIgnoredResolving(path: rule.root) {
                found.warnings.append("Skipped rule \(rule.id): its folder is protected or ignored")
            } else if let warning = fileSystem.symlinkedRootWarning(rule.root, ruleID: rule.id) {
                found.warnings.append(warning)
            } else {
                walk(rule.root, rule: rule, depth: 0, into: &found)
            }
            progress(Double(offset + 1) / total)
        }
        return ScanReport(module: name, items: found.items, startedAt: startedAt, finishedAt: clock.now(), warnings: found.warnings)
    }

    private struct Findings {
        /// Smaller items are left out (SPEC-011 `--min-size`).
        let minSize: Int64
        var items: [ScanItem] = []
        var warnings: [String] = []
    }

    private func walk(_ directory: URL, rule: PathRule, depth: Int, into found: inout Findings) {
        guard depth < Self.maxDepth, !Task.isCancelled else { return }
        let children: [URL]
        do {
            children = try fileSystem.contentsOfDirectory(at: directory)
        } catch MacGlanzError.notFound {
            return
        } catch {
            found.warnings.append("Could not read \(directory.path(percentEncoded: false)): \(String(describing: error))")
            return
        }
        for child in children {
            visit(child, rule: rule, depth: depth + 1, into: &found)
        }
    }

    private func visit(_ path: URL, rule: PathRule, depth: Int, into found: inout Findings) {
        guard canEnter(path), let attributes = try? fileSystem.attributes(of: path) else { return }
        switch attributes.kind {
        case .file:
            if rules.rule(for: path)?.id == rule.id {
                let sizes = DiskSizes(onDisk: attributes.size, freeable: attributes.freeable)
                report(path, sizes: sizes, rule: rule, into: &found)
            }
        case .directory:
            visitDirectory(path, rule: rule, depth: depth, into: &found)
        case .symbolicLink, .other:
            return
        }
    }

    private func visitDirectory(_ path: URL, rule: PathRule, depth: Int, into found: inout Findings) {
        guard let owner = rules.subtreeOwner(of: path) else {
            walk(path, rule: rule, depth: depth, into: &found)
            return
        }
        // When an earlier rule owns the whole folder, that rule reports it.
        guard owner.id == rule.id else { return }
        if canReportWhole(path, for: rule) {
            report(path, sizes: index.sizes(of: path), rule: rule, into: &found)
        } else {
            walk(path, rule: rule, depth: depth, into: &found)
        }
    }

    /// A folder is reported whole only when it is not protected as a whole, no earlier rule's root overlaps it and no
    /// ignored path lies inside it; otherwise its files are checked one by one.
    private func canReportWhole(_ directory: URL, for rule: PathRule) -> Bool {
        let earlier = rules.all.prefix { $0.id != rule.id }
        return !ProtectedPaths.isProtected(directory, homeDirectory: homeDirectory)
            && !earlier.contains { PathMath.overlaps($0.root, directory) }
            && !ignore.containsIgnoredPath(within: directory)
    }

    private func report(_ path: URL, sizes: DiskSizes, rule: PathRule, into found: inout Findings) {
        guard sizes.onDisk > 0, sizes.onDisk >= found.minSize,
              !ProtectedPaths.isProtected(path, homeDirectory: homeDirectory) else { return }
        let item = ScanItem(
            path: path, size: sizes.freeable, category: .systemJunk, ruleID: rule.id,
            fileID: fileSystem.identityOrNil(of: path), diskSize: sizes.onDisk
        )
        guard !ignore.isIgnored(item), !ignore.isIgnoredResolving(path: path) else { return }
        found.items.append(item)
    }

    /// Folders protected only as a whole, like `~/Library/Caches`, are looked into; `report` never lists them.
    private func canEnter(_ path: URL) -> Bool {
        ProtectedPaths.canEnter(path, homeDirectory: homeDirectory) && !ignore.isIgnored(path: path)
    }
}
