// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import Synchronization

/// Returns a fixed map for each root and records which roots were built.
public final class StubSpaceMapBuilder: SpaceMapBuilding {
    private let maps: [String: SpaceMap]
    private let builtRoots = Mutex<[String]>([])

    public init(_ maps: [SpaceMap]) {
        self.maps = Dictionary(maps.map { ($0.root.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    public var roots: [String] { builtRoots.withLock { $0 } }

    public func build(root: URL) async -> SpaceMap {
        let path = PathMath.path(of: root)
        builtRoots.withLock { $0.append(path) }
        return maps[path] ?? SpaceMap(root: SpaceNode(path: root, size: 0, kind: .directory, isProtected: false), warnings: [])
    }
}

/// Fixed sizes by path; every unlisted path is zero. Tests must never walk the real file system.
public struct StubDiskIndex: DiskIndexing {
    private let sizes: [String: Int64]

    public init(sizes: [String: Int64] = [:]) {
        self.sizes = sizes
    }

    public func size(of path: URL) -> Int64 { sizes[path.path] ?? 0 }
}

/// A fixed list of disks.
public struct StubVolumes: VolumeListing {
    private let volumes: [StorageVolume]

    public init(_ volumes: [StorageVolume] = []) {
        self.volumes = volumes
    }

    public func mountedVolumes() -> [StorageVolume] { volumes }
}
