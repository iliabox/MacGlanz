// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// On-disk size of a file or a whole folder. Symbolic links count as zero and are never
/// followed, so link loops cannot recurse. Caching and incremental updates come with
/// SPEC-003 (REQ-SCN-05).
public struct DiskIndex: DiskIndexing {
    static let maxDepth = 64
    /// On the startup disk these hold other volumes and the APFS data volume, which is already
    /// seen through firmlinks (/Users, /Applications…); walking them would count space twice.
    static let otherVolumeFolders = ["/Volumes", "/System/Volumes"]
    private let fileSystem: any FileSystemProviding

    public init(fileSystem: any FileSystemProviding) {
        self.fileSystem = fileSystem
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
