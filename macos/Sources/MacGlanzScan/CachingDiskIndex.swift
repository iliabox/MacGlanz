// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import Synchronization

/// A `DiskIndexing` that makes repeat scans incremental (SPEC-003 REQ-SCN-05): a folder whose
/// mtime matches the cache is not walked again, only changed paths are re-measured. The cache
/// (path → size + mtime) is persisted as JSON in Application Support, so it also survives app
/// restarts. Read-only like `DiskIndex`; symbolic links count as zero and are never followed.
public final class CachingDiskIndex: DiskIndexing {
    static let maxDepth = 64

    private struct Entry: Codable, Sendable, Equatable {
        var size: Int64
        var modifiedAt: Date?
    }

    private let fileSystem: any FileSystemProviding
    private let store: any FileStore
    private let cacheURL: URL
    /// nil until the first load from disk.
    private let lock = Mutex<[String: Entry]?>(nil)

    public init(fileSystem: any FileSystemProviding, store: any FileStore, cacheURL: URL) {
        self.fileSystem = fileSystem
        self.store = store
        self.cacheURL = cacheURL
    }

    /// `~/Library/Application Support/<bundle id>/disk-index-cache.json`.
    public static func defaultCacheLocation(bundleID: String = "dev.aistra.macglanz") -> URL {
        URL.applicationSupportDirectory
            .appending(component: bundleID, directoryHint: .isDirectory)
            .appending(component: "disk-index-cache.json", directoryHint: .notDirectory)
    }

    public func size(of path: URL) -> Int64 {
        _ = cache()
        let rootPath = PathMath.path(of: path)
        let skipped = DiskIndex.otherVolumeFolders.filter { !PathMath.isSameOrDescendant(rootPath, of: $0) }
        let total = size(of: path, depth: 0, skipped: skipped)
        saveCache()
        return total
    }

    private func size(of path: URL, depth: Int, skipped: [String]) -> Int64 {
        guard !Task.isCancelled, let attributes = try? fileSystem.attributes(of: path) else { return 0 }
        switch attributes.kind {
        case .file:
            return attributes.size
        case .directory:
            guard depth < Self.maxDepth else { return 0 }
            let key = PathMath.path(of: path)
            if let cached = cache()[key], cached.modifiedAt == attributes.modifiedAt {
                return cached.size
            }
            guard let children = try? fileSystem.contentsOfDirectory(at: path) else { return 0 }
            let total = children
                .filter { !skipped.contains(PathMath.path(of: $0)) }
                .reduce(0) { $0 + size(of: $1, depth: depth + 1, skipped: skipped) }
            lock.withLock { state in
                if state == nil { state = [:] }
                state?[key] = Entry(size: total, modifiedAt: attributes.modifiedAt)
            }
            return total
        case .symbolicLink, .other:
            return 0
        }
    }

    private func cache() -> [String: Entry] {
        lock.withLock { state in
            if let state { return state }
            let loaded = (try? store.data(contentsOf: cacheURL))
                .flatMap { try? JSONDecoder().decode([String: Entry].self, from: $0) } ?? [:]
            state = loaded
            return loaded
        }
    }

    private func saveCache() {
        let snapshot = lock.withLock { $0 ?? [:] }
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        try? store.write(data, to: cacheURL)
    }
}
