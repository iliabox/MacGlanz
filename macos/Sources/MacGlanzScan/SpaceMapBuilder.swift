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
    /// On the startup disk these hold other volumes and the APFS data volume, which is already
    /// seen through firmlinks (/Users, /Applications…); walking them would count space twice.
    static let otherVolumeFolders = DiskIndex.otherVolumeFolders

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
        let rootPath = PathMath.path(of: root)
        let skipped = Self.otherVolumeFolders.filter { !PathMath.isSameOrDescendant(rootPath, of: $0) }
        var walk = Walk(ignore: ignoreSource.current, skipped: skipped)
        let node = self.node(at: root, depth: 0, walk: &walk)
            ?? SpaceNode(path: root, size: 0, kind: .directory, isProtected: isProtected(root))
        return SpaceMap(root: node, warnings: walk.warnings)
    }

    private struct Walk {
        let ignore: IgnoreList
        /// Folders never walked into from this root.
        let skipped: [String]
        var warnings: [String] = []
    }

    /// nil for links, ignored paths, disks mounted below the root and anything that cannot be
    /// read as a file or folder.
    private func node(at path: URL, depth: Int, walk: inout Walk) -> SpaceNode? {
        guard !Task.isCancelled, !walk.ignore.isIgnored(path: path),
              !walk.skipped.contains(PathMath.path(of: path)) else { return nil }
        let attributes: FileAttributes
        do {
            attributes = try fileSystem.attributes(of: path)
        } catch {
            if depth == 0 { walk.warnings.append("Could not read \(PathMath.path(of: path)): \(String(describing: error))") }
            return nil
        }
        // A disk mounted inside a folder (a simulator image, say) has its own space: its file on
        // this disk is counted where it lies.
        if depth > 0, attributes.isVolume { return nil }
        switch attributes.kind {
        case .file:
            return SpaceNode(path: path, size: attributes.size, kind: .file, isProtected: isProtected(path))
        case .directory where LargeOldFilesScanner.isPackage(path):
            let size = children(of: path, depth: depth, walk: &walk).reduce(0) { $0 + $1.size }
            return SpaceNode(path: path, size: size, kind: .package, isProtected: isProtected(path))
        case .directory:
            let all = children(of: path, depth: depth, walk: &walk).sorted { $0.size > $1.size }
            let size = all.reduce(0) { $0 + $1.size }
            let kept = depth < detailDepth ? folded(all, in: path) : []
            return SpaceNode(path: path, size: size, kind: .directory, isProtected: isProtected(path), children: kept)
        case .symbolicLink, .other:
            return nil
        }
    }

    private func children(of directory: URL, depth: Int, walk: inout Walk) -> [SpaceNode] {
        guard depth < Self.maxDepth else { return [] }
        let paths: [URL]
        do {
            paths = try fileSystem.contentsOfDirectory(at: directory)
        } catch {
            walk.warnings.append("Could not read \(PathMath.path(of: directory)): \(String(describing: error))")
            return []
        }
        return paths.compactMap { node(at: $0, depth: depth + 1, walk: &walk) }.filter { $0.size > 0 }
    }

    /// The largest children, then one box for the rest. `children` is sorted largest first.
    private func folded(_ children: [SpaceNode], in directory: URL) -> [SpaceNode] {
        guard children.count > maxChildren else { return children }
        let rest = children.dropFirst(maxChildren)
        let others = SpaceNode(
            path: directory.appending(component: SpaceNode.othersName), size: rest.reduce(0) { $0 + $1.size },
            kind: .others(count: rest.count), isProtected: true
        )
        return Array(children.prefix(maxChildren)) + [others]
    }

    private func isProtected(_ path: URL) -> Bool {
        ProtectedPaths.isProtected(path, homeDirectory: homeDirectory)
    }
}
