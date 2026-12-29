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
    /// Folders at the top of the startup disk that lead to files by other paths: `/.nofollow` lists
    /// the whole disk again. `ProtectedPaths` does not know a file by such a path, so no walk enters
    /// them from above; one chosen as the root is read.
    static let magicFolders: Set<String> = ["/.nofollow", "/.resolve", "/.vol"]

    /// What a walk that adds up sizes from `rootPath` leaves out.
    static func skippedFolders(from rootPath: String) -> Set<String> {
        Set((otherVolumeFolders + magicFolders).filter { !PathMath.isSameOrDescendant(rootPath, of: $0) })
    }

    private let fileSystem: any FileAttributesReading & DirectoryListing

    public init(fileSystem: any FileAttributesReading & DirectoryListing) {
        self.fileSystem = fileSystem
    }

    /// `~/Library/Application Support/<bundle id>/disk-index-cache.json`: the size cache of earlier
    /// versions. It could reach hundreds of megabytes and nothing reads it any more.
    public static func obsoleteCacheLocation(bundleID: String = AppConstants.bundleID) -> URL {
        URL.applicationSupportDirectory
            .appending(component: bundleID, directoryHint: .isDirectory)
            .appending(component: "disk-index-cache.json", directoryHint: .notDirectory)
    }

    public static func removeObsoleteCache(store: any FileWriting, at location: URL = obsoleteCacheLocation()) {
        guard store.exists(location) else { return }
        try? store.removeItem(at: location)
    }

    public func size(of path: URL) -> Int64 {
        measure(of: path).bytes
    }

    public func sizes(of path: URL) -> DiskSizes {
        let sum = walked(path, excluding: [])
        return DiskSizes(onDisk: sum.bytes, freeable: sum.freeable)
    }

    public func measure(of path: URL) -> (bytes: Int64, complete: Bool) {
        let sum = walked(path, excluding: [])
        return (sum.bytes, sum.complete)
    }

    /// The excluded folders are not walked at all. A folder that does not exist holds nothing, so
    /// its size is complete, unlike that of a folder that cannot be read.
    public func measure(of path: URL, excluding excluded: [URL]) -> (bytes: Int64, complete: Bool) {
        do {
            _ = try fileSystem.attributes(of: path)
        } catch MacGlanzError.notFound {
            return (0, true)
        } catch {
            return (0, false)
        }
        let sum = walked(path, excluding: excluded)
        return (sum.bytes, sum.complete)
    }

    private func walked(_ path: URL, excluding excluded: [URL]) -> Sum {
        let rootPath = PathMath.path(of: path)
        let skipped = Self.skippedFolders(from: rootPath).union(excluded.map { PathMath.path(of: $0) })
        let walk = Walk(skipped: skipped, workers: ParallelWalk())
        var total = walk.workers.run { sum(of: path, at: rootPath, depth: 0, walk: walk) }
        total.complete = total.complete && !Task.isCancelled
        return total
    }

    /// The newest change among the files in a folder, or of the folder itself when it holds none.
    /// Links are not followed and do not count.
    public func newestChange(of path: URL) -> Date? {
        guard let newest = newest(in: path, depth: 0) else { return nil }
        return newest.file ?? (try? fileSystem.attributes(of: path))?.modifiedAt
    }

    /// `file` is nil for a folder without files.
    private struct Newest {
        let file: Date?
    }

    /// Nil when something cannot be read.
    private func newest(in path: URL, depth: Int) -> Newest? {
        guard !Task.isCancelled, let attributes = try? fileSystem.attributes(of: path) else { return nil }
        switch attributes.kind {
        case .file:
            return attributes.modifiedAt.map { Newest(file: $0) }
        case .directory:
            guard depth < Self.maxDepth, let children = try? fileSystem.contentsOfDirectory(at: path) else { return nil }
            var latest: Date?
            for child in children {
                guard let found = newest(in: child, depth: depth + 1) else { return nil }
                latest = [latest, found.file].compactMap { $0 }.max()
            }
            return Newest(file: latest)
        case .symbolicLink, .other:
            return Newest(file: nil)
        }
    }

    private struct Walk: Sendable {
        let skipped: Set<String>
        let workers: ParallelWalk
    }

    /// `complete` is false when anything was left out of the sum.
    private struct Sum: Sendable {
        var bytes: Int64 = 0
        var freeable: Int64 = 0
        var complete = true
    }

    /// `location` is `path` as text, to compare with the skipped folders.
    private func sum(of path: URL, at location: String, depth: Int, walk: Walk) -> Sum {
        guard !walk.workers.isCancelled, let attributes = try? fileSystem.attributes(of: path) else {
            return Sum(complete: false)
        }
        switch attributes.kind {
        case .file:
            return Sum(bytes: attributes.size, freeable: attributes.freeable)
        case .directory:
            // A disk mounted inside the folder (a simulator image, say) has its own space: its
            // file on this disk is counted where it lies.
            if depth > 0, attributes.isVolume { return Sum() }
            guard depth < Self.maxDepth, let children = try? fileSystem.contentsOfDirectory(at: path) else {
                return Sum(complete: false)
            }
            let parts = walk.workers.map(children, atDepth: depth) { child in
                let entry = PathMath.path(appending: child.lastPathComponent, to: location)
                guard !walk.skipped.contains(entry) else { return Sum() }
                return sum(of: child, at: entry, depth: depth + 1, walk: walk)
            }
            return parts.reduce(into: Sum()) { total, part in
                total.bytes += part.bytes
                total.freeable += part.freeable
                total.complete = total.complete && part.complete
            }
        case .symbolicLink, .other:
            return Sum()
        }
    }
}
