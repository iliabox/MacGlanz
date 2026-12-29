// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// Builds the Space Map in one read-only walk (SPEC-005 REQ-STO-01/05). Every folder is summed
/// to the bottom, but only the first `detailDepth` levels keep their children, and each folder
/// keeps its `maxChildren` largest children with the rest folded into one box, so a whole home
/// folder fits in memory. A deeper folder is opened by building the map from it.
public struct SpaceMapBuilder: SpaceMapBuilding {
    static let maxDepth = 64
    private let fileSystem: any FileAttributesReading & DirectoryListing
    private let ignoreSource: any IgnoreListProviding
    private let homeDirectory: URL
    private let maxChildren: Int
    private let detailDepth: Int

    public init(
        fileSystem: any FileAttributesReading & DirectoryListing, ignore: any IgnoreListProviding,
        homeDirectory: URL,
        maxChildren: Int = 40, detailDepth: Int = 6
    ) {
        self.fileSystem = fileSystem
        self.ignoreSource = ignore
        self.homeDirectory = homeDirectory
        self.maxChildren = max(1, maxChildren)
        self.detailDepth = detailDepth
    }

    public func build(root: URL) async -> SpaceMap {
        let location = WalkLocation(root: root)
        let walk = Walk(
            ignore: ignoreSource.current,
            skipped: DiskIndex.skippedFolders(from: location.path),
            checker: ProtectedPaths.Checker(homeDirectory: homeDirectory), workers: ParallelWalk()
        )
        let found = walk.workers.run { node(at: location, depth: 0, walk: walk) }
        let node = found.node
            ?? SpaceNode(path: root, size: 0, kind: .directory, isProtected: walk.checker.isProtected(location))
        return SpaceMap(root: node, warnings: found.warnings)
    }

    private struct Walk: Sendable {
        let ignore: IgnoreList
        /// Folders never walked into from this root.
        let skipped: Set<String>
        let checker: ProtectedPaths.Checker
        let workers: ParallelWalk
    }

    /// What one entry and everything below it gave.
    private struct Found: Sendable {
        var node: SpaceNode?
        var warnings: [String] = []
    }

    /// No node for links, ignored paths, disks mounted below the root and anything that cannot be
    /// read as a file or folder.
    private func node(at location: WalkLocation, depth: Int, walk: Walk) -> Found {
        let path = location.url
        guard !walk.workers.isCancelled, !walk.ignore.isIgnored(standardizedPath: location.path),
              !walk.skipped.contains(location.path) else { return Found() }
        let attributes: FileAttributes
        do {
            attributes = try fileSystem.attributes(of: path)
        } catch {
            let warning = "Could not read \(PathMath.path(of: path)): \(String(describing: error))"
            return Found(warnings: depth == 0 ? [warning] : [])
        }
        // A disk mounted inside a folder (a simulator image, say) has its own space: its file on
        // this disk is counted where it lies.
        if depth > 0, attributes.isVolume { return Found() }
        let isProtected = { walk.checker.isProtected(location) }
        switch attributes.kind {
        case .file:
            return Found(node: SpaceNode(
                path: path, size: attributes.size, kind: .file, isProtected: isProtected(), freeableSize: attributes.freeable
            ))
        case .directory where LargeOldFilesScanner.isPackage(path):
            let inside = children(of: location, depth: depth, walk: walk)
            let size = inside.nodes.reduce(0) { $0 + $1.size }
            let package = SpaceNode(
                path: path, size: size, kind: .package, isProtected: isProtected(),
                freeableSize: inside.nodes.reduce(0) { $0 + $1.freeableSize }
            )
            return Found(node: package, warnings: inside.warnings)
        case .directory:
            let inside = children(of: location, depth: depth, walk: walk)
            let all = inside.nodes.sorted { $0.size > $1.size }
            let size = all.reduce(0) { $0 + $1.size }
            let kept = depth < detailDepth ? folded(all, in: path) : []
            let node = SpaceNode(
                path: path, size: size, kind: .directory, isProtected: isProtected(), children: kept,
                freeableSize: all.reduce(0) { $0 + $1.freeableSize }
            )
            return Found(node: node, warnings: inside.warnings)
        case .symbolicLink, .other:
            return Found()
        }
    }

    private func children(of directory: WalkLocation, depth: Int, walk: Walk) -> (nodes: [SpaceNode], warnings: [String]) {
        guard depth < Self.maxDepth else { return ([], []) }
        let paths: [URL]
        do {
            paths = try fileSystem.contentsOfDirectory(at: directory.url)
        } catch {
            return ([], ["Could not read \(PathMath.path(of: directory.url)): \(String(describing: error))"])
        }
        let found = walk.workers.map(paths, atDepth: depth) {
            node(at: directory.entry($0), depth: depth + 1, walk: walk)
        }
        return (found.compactMap(\.node).filter { $0.size > 0 }, found.flatMap(\.warnings))
    }

    /// The largest children, then one box for the rest. `children` is sorted largest first.
    private func folded(_ children: [SpaceNode], in directory: URL) -> [SpaceNode] {
        guard children.count > maxChildren else { return children }
        let rest = children.dropFirst(maxChildren)
        let others = SpaceNode(
            path: directory.appending(component: SpaceNode.othersName), size: rest.reduce(0) { $0 + $1.size },
            kind: .others(count: rest.count), isProtected: true, freeableSize: rest.reduce(0) { $0 + $1.freeableSize }
        )
        return Array(children.prefix(maxChildren)) + [others]
    }
}
