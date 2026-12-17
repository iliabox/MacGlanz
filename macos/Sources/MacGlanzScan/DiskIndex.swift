// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// On-disk size of a file or a whole folder. Symbolic links count as zero and are never
/// followed, so link loops cannot recurse. Nothing is cached: a folder's modification date does
/// not change when a file deeper inside grows, so a remembered size cannot be trusted.
public struct DiskIndex: DiskIndexing {
    static let maxDepth = 64
    /// On the startup disk these hold other volumes and the APFS data volume, which is already
    /// seen through firmlinks (/Users, /Applications…); walking them would count space twice.
    static let otherVolumeFolders = ["/Volumes", "/System/Volumes"]
    private let fileSystem: any FileSystemProviding

    public init(fileSystem: any FileSystemProviding) {
        self.fileSystem = fileSystem
    }

    /// `~/Library/Application Support/<bundle id>/disk-index-cache.json`: the size cache of earlier
    /// versions. It could reach hundreds of megabytes and nothing reads it any more.
    public static func obsoleteCacheLocation(bundleID: String = AppConstants.bundleID) -> URL {
        URL.applicationSupportDirectory
            .appending(component: bundleID, directoryHint: .isDirectory)
            .appending(component: "disk-index-cache.json", directoryHint: .notDirectory)
    }

    public static func removeObsoleteCache(store: any FileStore, at location: URL = obsoleteCacheLocation()) {
        guard store.exists(location) else { return }
        try? store.removeItem(at: location)
    }

    public func size(of path: URL) -> Int64 {
        let rootPath = PathMath.path(of: path)
        let skipped = Self.otherVolumeFolders.filter { !PathMath.isSameOrDescendant(rootPath, of: $0) }
        return size(of: path, depth: 0, skipped: skipped)
    }

    private func size(of path: URL, depth: Int, skipped: [String]) -> Int64 {
        guard !Task.isCancelled, let attributes = try? fileSystem.attributes(of: path) else { return 0 }
        switch attributes.kind {
        case .file:
            return attributes.size
        case .directory:
            guard depth < Self.maxDepth, let children = try? fileSystem.contentsOfDirectory(at: path) else { return 0 }
            return children
                .filter { !skipped.contains(PathMath.path(of: $0)) }
                .reduce(0) { $0 + size(of: $1, depth: depth + 1, skipped: skipped) }
        case .symbolicLink, .other:
            return 0
        }
    }
}
