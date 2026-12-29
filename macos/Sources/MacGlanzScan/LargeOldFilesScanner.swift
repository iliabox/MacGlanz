// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// Large & old files (SPEC-005 REQ-STO-02): files of at least `minSize`, or not changed since
/// `olderThan` and at least `oldMinSize` (tiny old files are not worth a list),
/// under the given roots. Read only (REQ-SCN-06); protected, ignored, trashed and
/// linked paths are never reported (REQ-STO-05).
///
/// Packages (apps, Photos and music libraries, bundles…) are never opened: moving one file
/// out of them would break them. A package that meets the limits is reported as one item
/// with its total size. `excluding` folders (the app passes `~/Library`) are never entered.
public final class LargeOldFilesScanner: Scanning {
    public static let maxDepth = 12
    /// SPEC-005 defaults, used when the scan context does not set its own limits.
    public static let defaultMinSize: Int64 = 100_000_000
    public static let defaultMaxAge: TimeInterval = 365 * 86_400
    /// An old file is listed only from this size.
    public static let oldMinSize: Int64 = 10_000_000
    /// Folder extensions macOS treats as one document.
    public static let packageExtensions: Set<String> = [
        "app", "bundle", "framework", "plugin", "kext", "pkg", "mpkg", "xcarchive",
        "photoslibrary", "photolibrary", "migratedphotolibrary", "aplibrary", "lrlibrary", "lrdata",
        "musiclibrary", "tvlibrary", "imovielibrary", "fcpbundle", "logicx", "band",
        "sparsebundle", "vmwarevm", "pvm", "utm"
    ]
    public let name = "large-old-files"

    private let fileSystem: any FileAttributesReading & DirectoryListing & FileIdentityReading
    private let index: any DiskIndexing
    private let roots: [URL]
    private let excluded: [URL]
    private let ignoreSource: any IgnoreListProviding
    /// Read on every use, so a path the user ignores counts from the next scan or clean (REQ-SAF-03).
    private var ignore: IgnoreList { ignoreSource.current }
    private let homeDirectory: URL
    private let clock: any Clock

    public init(
        fileSystem: any FileAttributesReading & DirectoryListing & FileIdentityReading,
        index: any DiskIndexing,
        roots: [URL],
        excluding: [URL] = [],
        ignore: any IgnoreListProviding,
        homeDirectory: URL,
        clock: any Clock = SystemClock()
    ) {
        self.fileSystem = fileSystem
        self.index = index
        self.roots = roots
        self.excluded = excluding
        self.ignoreSource = ignore
        self.homeDirectory = homeDirectory
        self.clock = clock
    }

    /// `context.roots`, `minSize` and `olderThan` replace the configured roots and the defaults when set.
    public func scan(_ context: ScanContext, progress: @escaping @Sendable (Double) -> Void) async -> ScanReport {
        let startedAt = clock.now()
        let limits = Limits(
            minSize: context.minSize > 0 ? context.minSize : Self.defaultMinSize,
            olderThan: context.olderThan ?? clock.now().addingTimeInterval(-Self.defaultMaxAge)
        )
        let roots = context.roots.isEmpty ? self.roots : context.roots
        var found = Findings()
        let walk = Walk(
            limits: limits, excluded: excluded.map { PathMath.path(of: $0) }, ignore: ignore,
            checker: ProtectedPaths.Checker(homeDirectory: homeDirectory), workers: ParallelWalk()
        )
        for (offset, root) in roots.enumerated() {
            if Task.isCancelled { break }
            let location = WalkLocation(root: root)
            if !canEnter(location, walk: walk) {
                found.warnings.append("Skipped \(location.path): it is protected or ignored")
            } else {
                found.add(walk.workers.run { entries(of: location, depth: 0, walk: walk) })
            }
            progress(Double(offset + 1) / Double(max(roots.count, 1)))
        }
        return ScanReport(module: name, items: found.items, startedAt: startedAt, finishedAt: clock.now(), warnings: found.warnings)
    }

    private struct Limits: Sendable {
        let minSize: Int64
        let olderThan: Date

        func match(size: Int64, modifiedAt: Date?) -> Bool {
            if size >= minSize { return true }
            guard size >= LargeOldFilesScanner.oldMinSize else { return false }
            return modifiedAt.map { $0 < olderThan } ?? false
        }
    }

    private struct Findings: Sendable {
        var items: [ScanItem] = []
        var warnings: [String] = []

        mutating func add(_ other: Findings) {
            items += other.items
            warnings += other.warnings
        }
    }

    private struct Walk: Sendable {
        let limits: Limits
        let excluded: [String]
        let ignore: IgnoreList
        let checker: ProtectedPaths.Checker
        let workers: ParallelWalk
    }

    private func entries(of directory: WalkLocation, depth: Int, walk: Walk) -> Findings {
        var found = Findings()
        guard depth < Self.maxDepth, !walk.workers.isCancelled else { return found }
        let children: [URL]
        do {
            children = try fileSystem.contentsOfDirectory(at: directory.url)
        } catch MacGlanzError.notFound {
            return found
        } catch {
            found.warnings.append("Could not read \(directory.url.path(percentEncoded: false)): \(String(describing: error))")
            return found
        }
        let parts = walk.workers.map(children, atDepth: depth) { child in
            let location = directory.entry(child)
            guard !DiskIndex.magicFolders.contains(location.path) else { return Findings() }
            return canEnter(location, walk: walk) ? visit(location, depth: depth + 1, walk: walk) : Findings()
        }
        for part in parts {
            found.add(part)
        }
        return found
    }

    private func visit(_ location: WalkLocation, depth: Int, walk: Walk) -> Findings {
        let path = location.url
        var found = Findings()
        guard let attributes = try? fileSystem.attributes(of: path) else { return found }
        switch attributes.kind {
        case .file:
            let sizes = DiskSizes(onDisk: attributes.size, freeable: attributes.freeable)
            report(path, sizes: sizes, modifiedAt: attributes.modifiedAt, limits: walk.limits, into: &found)
        case .directory where Self.isPackage(path):
            report(path, sizes: index.sizes(of: path), modifiedAt: attributes.modifiedAt, limits: walk.limits, into: &found)
        case .directory:
            return entries(of: location, depth: depth, walk: walk)
        case .symbolicLink, .other:
            break
        }
        return found
    }

    private func report(_ path: URL, sizes: DiskSizes, modifiedAt: Date?, limits: Limits, into found: inout Findings) {
        guard limits.match(size: sizes.onDisk, modifiedAt: modifiedAt),
              !ProtectedPaths.isProtected(path, homeDirectory: homeDirectory) else { return }
        let item = ScanItem(
            path: path, size: sizes.freeable, category: .largeOldFiles, modifiedAt: modifiedAt,
            fileID: fileSystem.identityOrNil(of: path), diskSize: sizes.onDisk
        )
        // A package moves as a whole, so an ignored path inside keeps all of it.
        guard !ignore.isIgnored(item), !ignore.isIgnoredResolving(path: path), !ignore.containsIgnoredPath(within: path) else { return }
        found.items.append(item)
    }

    static func isPackage(_ url: URL) -> Bool {
        packageExtensions.contains(url.pathExtension.lowercased())
    }

    /// Folders and files the walk may visit: outside protected trees, excluded folders, the
    /// ignore list and the Trash.
    private func canEnter(_ location: WalkLocation, walk: Walk) -> Bool {
        !walk.excluded.contains { PathMath.isSameOrDescendant(location.path, of: $0) }
            && walk.checker.canEnter(location)
            && !walk.ignore.isIgnored(standardizedPath: location.path)
            && !PathMath.isInTrash(standardizedPath: location.path)
    }
}
