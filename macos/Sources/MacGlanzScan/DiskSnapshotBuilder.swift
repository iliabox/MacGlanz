// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// Builds a `DiskSnapshot` in one read-only walk of a root folder (SPEC-015 REQ-HST-01): every
/// file becomes a `PathSize` and only the `maxEntries` largest are kept, so a whole home folder
/// fits in memory. Symbolic links are never followed; ignored paths, unreadable folders and, from
/// above, the folders that would count space twice (`DiskIndex.skippedFolders`) are skipped.
public struct DiskSnapshotBuilder: SnapshotCapturing {
    /// REQ-HST-01: the top N = 100k entries of the disk index go into a snapshot.
    public static let defaultMaxEntries = 100_000
    static let maxDepth = 64

    private let fileSystem: any FileAttributesReading & DirectoryListing
    private let ignoreSource: any IgnoreListProviding
    private let maxEntries: Int

    public init(
        fileSystem: any FileAttributesReading & DirectoryListing, ignore: any IgnoreListProviding,
        maxEntries: Int = Self.defaultMaxEntries
    ) {
        self.fileSystem = fileSystem
        self.ignoreSource = ignore
        self.maxEntries = max(1, maxEntries)
    }

    public func capture(root: URL, takenAt: Date) async -> DiskSnapshot {
        let location = WalkLocation(root: root)
        let walk = Walk(
            ignore: ignoreSource.current, skipped: DiskIndex.skippedFolders(from: location.path), workers: ParallelWalk()
        )
        let collected = walk.workers.run {
            var collected: [PathSize] = []
            self.walk(at: location, depth: 0, walk: walk, collected: &collected)
            return collected
        }
        let entries = largest(collected).sorted { $0.path < $1.path }
        return DiskSnapshot(takenAt: takenAt, entries: entries)
    }

    private struct Walk: Sendable {
        let ignore: IgnoreList
        /// Folders never walked into from this root.
        let skipped: Set<String>
        let workers: ParallelWalk
    }

    /// The largest first; files of one size stay in the order of the walk, as `sorted` keeps it.
    private func largest(_ entries: [PathSize]) -> [PathSize] {
        Array(entries.sorted { $0.size > $1.size }.prefix(maxEntries))
    }

    private func walk(at location: WalkLocation, depth: Int, walk: Walk, collected: inout [PathSize]) {
        guard !walk.workers.isCancelled, !walk.ignore.isIgnored(standardizedPath: location.path),
              !walk.skipped.contains(location.path) else { return }
        let attributes: FileAttributes
        do {
            attributes = try fileSystem.attributes(of: location.url)
        } catch {
            return
        }
        switch attributes.kind {
        case .file:
            if attributes.size > 0 {
                collected.append(PathSize(path: location.path, size: attributes.size))
            }
        case .directory:
            guard depth < Self.maxDepth,
                  let children = try? fileSystem.contentsOfDirectory(at: location.url) else { return }
            guard depth < ParallelWalk.depth else {
                for child in children {
                    self.walk(at: location.entry(child), depth: depth + 1, walk: walk, collected: &collected)
                }
                return
            }
            let parts = walk.workers.map(children, atDepth: depth) { child in
                var part: [PathSize] = []
                self.walk(at: location.entry(child), depth: depth + 1, walk: walk, collected: &part)
                // No part can give more than the whole keeps.
                return part.count > maxEntries ? largest(part) : part
            }
            for part in parts {
                collected += part
            }
        case .symbolicLink, .other:
            return
        }
    }
}
