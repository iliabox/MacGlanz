// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// Finds files with the same content (SPEC-006): group by size on disk and length, hash only those
/// that repeat
/// and whose first and last bytes agree, group by hash. Hard links to one file are one file under several names, not copies.
/// In each group the first path alphabetically is the original and is never offered
/// (REQ-DUP-03), except that a file with more hard-linked names comes first: moving one of them
/// frees nothing. Read only; packages (.app, Photos libraries…) are never opened, so a file
/// inside one is never offered, and protected, excluded, ignored and trashed paths are skipped.
public final class DuplicateFinder: Scanning, DuplicateFinding {
    public static let maxDepth = 32
    public let name = "duplicates"
    /// The app's smallest file, so the list is not flooded with tiny copies.
    public static let appMinimumSize: Int64 = 1_048_576

    private let fileSystem: any FileAttributesReading & DirectoryListing & FileIdentityReading
    private let hasher: any Hashing
    private let roots: [URL]
    private let excluded: [URL]
    private let ignoreSource: any IgnoreListProviding
    private let homeDirectory: URL
    private let minSize: Int64
    private let clock: any Clock

    /// `minSize` is the default smallest file checked; empty files are never duplicates.
    public init(
        fileSystem: any FileAttributesReading & DirectoryListing & FileIdentityReading, hasher: any Hashing,
        roots: [URL], excluding: [URL] = [],
        ignore: any IgnoreListProviding, homeDirectory: URL,
        minSize: Int64 = 1, clock: any Clock = SystemClock()
    ) {
        self.fileSystem = fileSystem
        self.hasher = hasher
        self.roots = roots
        self.excluded = excluding
        self.ignoreSource = ignore
        self.homeDirectory = homeDirectory
        self.minSize = minSize
        self.clock = clock
    }

    /// `context.roots` and `context.minSize` replace the configured ones when set.
    public func findDuplicates(
        _ context: ScanContext, progress: @escaping @Sendable (Double) -> Void = { _ in }
    ) async -> DuplicateResult {
        var walk = Walk(ignore: ignoreSource.current, minSize: max(1, context.minSize > 0 ? context.minSize : minSize))
        for root in context.roots.isEmpty ? roots : context.roots {
            collect(root, depth: 0, walk: &walk)
        }
        let sameSize = Self.repeatingSizes(distinctFiles(Self.repeatingSizes(walk.files)))
        var hashed: [GroupKey: [Candidate]] = [:]
        let alike = sameEnds(sameSize, warnings: &walk.warnings)
        for (offset, file) in alike.enumerated() {
            if Task.isCancelled { break }
            do {
                hashed[GroupKey(size: file.size, hash: try hasher.hash(file.path)), default: []].append(file)
            } catch {
                walk.warnings.append(Self.unreadable(file, error))
            }
            progress(Double(offset + 1) / Double(alike.count))
        }
        progress(1)
        let groups = hashed.compactMap { key, files -> DuplicateGroup? in
            let sorted = files.sorted { ($1.names, PathMath.path(of: $0.path)) < ($0.names, PathMath.path(of: $1.path)) }.map(\.path)
            guard let original = sorted.first, sorted.count > 1 else { return nil }
            return DuplicateGroup(hash: key.hash, size: key.size, original: original, copies: Array(sorted.dropFirst()))
        }
        .sorted { ($0.reclaimableBytes, $1.hash) > ($1.reclaimableBytes, $0.hash) }
        return DuplicateResult(groups: groups, warnings: walk.warnings)
    }

    /// Every copy as an item; the originals are never in the report.
    public func scan(_ context: ScanContext, progress: @escaping @Sendable (Double) -> Void) async -> ScanReport {
        let startedAt = clock.now()
        let result = await findDuplicates(context, progress: progress)
        let items = result.groups.flatMap { group in
            group.copies.map {
                ScanItem(path: $0, size: group.size, category: .duplicates, fileID: fileSystem.identityOrNil(of: $0))
            }
        }
        return ScanReport(module: name, items: items, startedAt: startedAt, finishedAt: clock.now(), warnings: result.warnings)
    }

    private struct GroupKey: Hashable {
        let size: Int64
        let hash: String
    }

    private struct Candidate {
        let path: URL
        let size: Int64
        /// Bytes of content. `size` is rounded to whole blocks, so files of different lengths share it.
        let length: Int64
        /// How many of the paths found are this file: more than one for hard links.
        var names = 1
    }

    /// Files this short are read whole at once: looking at their ends first would save nothing.
    private static let shortFile = Int64(2 * SHA256Hasher.endSize)

    private func sameEnds(_ files: [Candidate], warnings: inout [String]) -> [Candidate] {
        var alike: [Ends: [Candidate]] = [:]
        for file in files {
            if Task.isCancelled { break }
            do {
                let print = file.length > Self.shortFile ? try hasher.fingerprint(file.path) : ""
                alike[Ends(sizes: Sizes(onDisk: file.size, length: file.length), print: print), default: []].append(file)
            } catch {
                warnings.append(Self.unreadable(file, error))
            }
        }
        return alike.values.filter { $0.count > 1 }.flatMap { $0 }
    }

    private static func unreadable(_ file: Candidate, _ error: any Error) -> String {
        "Could not read \(PathMath.path(of: file.path)): \(String(describing: error))"
    }

    private struct Ends: Hashable {
        let sizes: Sizes
        let print: String
    }

    private struct Sizes: Hashable {
        let onDisk: Int64
        let length: Int64
    }

    private static func repeatingSizes(_ files: [Candidate]) -> [Candidate] {
        Dictionary(grouping: files) { Sizes(onDisk: $0.size, length: $0.length) }.values.filter { $0.count > 1 }.flatMap { $0 }
    }

    /// One entry for each file on disk, under its first path alphabetically: paths with the same
    /// device and inode are hard links. A path whose identity is unknown stays a file of its own.
    private func distinctFiles(_ files: [Candidate]) -> [Candidate] {
        var found: [FileIdentity: Int] = [:]
        var distinct: [Candidate] = []
        for file in files.sorted(by: { PathMath.path(of: $0.path) < PathMath.path(of: $1.path) }) {
            if Task.isCancelled { break }
            if let identity = fileSystem.identityOrNil(of: file.path) {
                if let index = found[identity] {
                    distinct[index].names += 1
                    continue
                }
                found[identity] = distinct.count
            }
            distinct.append(file)
        }
        return distinct
    }

    private struct Walk {
        let ignore: IgnoreList
        let minSize: Int64
        var files: [Candidate] = []
        var warnings: [String] = []
    }

    private func collect(_ path: URL, depth: Int, walk: inout Walk) {
        guard depth < Self.maxDepth, !Task.isCancelled, canEnter(path, ignore: walk.ignore),
              let attributes = try? fileSystem.attributes(of: path) else { return }
        switch attributes.kind {
        case .file:
            guard attributes.size >= walk.minSize, !ProtectedPaths.isProtected(path, homeDirectory: homeDirectory) else { return }
            walk.files.append(Candidate(path: path, size: attributes.size, length: attributes.logicalSize))
        case .directory where LargeOldFilesScanner.isPackage(path):
            return
        case .directory:
            do {
                let isTop = PathMath.path(of: path) == "/"
                for child in try fileSystem.contentsOfDirectory(at: path) {
                    if isTop, DiskIndex.magicFolders.contains(PathMath.path(of: child)) { continue }
                    collect(child, depth: depth + 1, walk: &walk)
                }
            } catch MacGlanzError.notFound {
                return
            } catch {
                walk.warnings.append("Could not read \(PathMath.path(of: path)): \(String(describing: error))")
            }
        case .symbolicLink, .other:
            return
        }
    }

    private func canEnter(_ path: URL, ignore: IgnoreList) -> Bool {
        !excluded.contains { PathMath.isSameOrDescendant(path, of: $0) }
            && ProtectedPaths.canEnter(path, homeDirectory: homeDirectory)
            && !ignore.isIgnored(path: path)
            && !PathMath.isInTrash(path)
    }
}
