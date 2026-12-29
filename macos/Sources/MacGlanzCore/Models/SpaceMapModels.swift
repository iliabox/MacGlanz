// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// One box of the Space Map (SPEC-005 §4).
public struct SpaceNode: Identifiable, Sendable, Equatable {
    public enum Kind: Sendable, Equatable {
        case file
        case directory
        /// An app, library or bundle: shown whole, never opened (SPEC-005 §6).
        case package
        /// The smaller children of a folder, folded into one box.
        case others(count: Int)
    }

    /// The name of the folded box; the UI shows its own localized text.
    public static let othersName = "…"

    public let path: URL
    /// What it takes on disk.
    public let size: Int64
    /// What removing it is sure to free: less when it shares space through clones or hard links.
    public let freeableSize: Int64
    public let kind: Kind
    /// Read-only in the map: protected paths can never be picked for cleaning (REQ-STO-05).
    public let isProtected: Bool
    /// Largest first. Empty for files, packages, folded boxes and folders below the detail depth.
    public let children: [SpaceNode]

    public init(
        path: URL, size: Int64, kind: Kind, isProtected: Bool, children: [SpaceNode] = [], freeableSize: Int64? = nil
    ) {
        self.path = path
        self.size = size
        self.freeableSize = freeableSize ?? size
        self.kind = kind
        self.isProtected = isProtected
        self.children = children
    }

    /// The path; a folded box sits at `<folder>/…`, so every id in a map is unique.
    public var id: String { PathMath.path(of: path) }

    public var name: String { path.lastPathComponent }

    /// A folder the user can click into (packages and folded boxes cannot be opened).
    public var canOpen: Bool { kind == .directory }
}

/// A built map and what could not be read.
public struct SpaceMap: Sendable, Equatable {
    public let root: SpaceNode
    public let warnings: [String]

    public init(root: SpaceNode, warnings: [String]) {
        self.root = root
        self.warnings = warnings
    }
}

/// Builds the Space Map for a folder or volume, read only (SPEC-005 §5).
public protocol SpaceMapBuilding: Sendable {
    func build(root: URL) async -> SpaceMap
}

extension SpaceNode {
    /// The same tree without `path`; every folder above it shrinks by its size.
    public func removing(_ path: URL) -> SpaceNode {
        let target = PathMath.path(of: path)
        guard PathMath.isSameOrDescendant(target, of: id), target != id,
              let removed = node(at: target) else { return self }
        let children = children.compactMap { child -> SpaceNode? in
            child.id == target ? nil : child.removing(path)
        }
        return SpaceNode(
            path: self.path, size: size - removed.size, kind: kind, isProtected: isProtected, children: children,
            freeableSize: freeableSize - removed.freeableSize
        )
    }

    /// The node at `target` inside this tree, nil when it is not shown.
    private func node(at target: String) -> SpaceNode? {
        if id == target { return self }
        return children.lazy.compactMap { child in
            PathMath.isSameOrDescendant(target, of: child.id) ? child.node(at: target) : nil
        }.first
    }
}

/// A mounted disk the Space Map can show (SPEC-005 REQ-STO-04).
public struct StorageVolume: Identifiable, Sendable, Equatable {
    public let url: URL
    public let name: String
    /// The startup disk ("Macintosh HD").
    public let isStartup: Bool

    public init(url: URL, name: String, isStartup: Bool) {
        self.url = url
        self.name = name
        self.isStartup = isStartup
    }

    public var id: String { PathMath.path(of: url) }
}

/// Lists the startup disk and the external disks that are mounted now.
public protocol VolumeListing: Sendable {
    func mountedVolumes() -> [StorageVolume]
}
