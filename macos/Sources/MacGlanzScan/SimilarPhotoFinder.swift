// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// Finds near-identical photos (SPEC-017): walks the roots read-only, decodes image files
/// through the pixel port, hashes them (dHash default, pHash stricter opt-in) and groups them
/// by hamming distance. iCloud placeholders are listed as "not downloaded" and never sent
/// to the decoder; corrupt/unsupported files are skipped with a warning. Nothing is moved.
public final class SimilarPhotoFinder: SimilarPhotoFinding {
    public static let maxDepth = 12
    /// Image extensions decoded through ImageIO (REQ-PHO-05): HEIC/HEIF, JPEG, PNG, common RAW.
    public static let imageExtensions: Set<String> = [
        "heic", "heif", "hif", "jpg", "jpeg", "png", "dng", "cr2", "cr3", "nef", "arw", "orf", "rw2"
    ]
    /// The `.mov` companion of a Live Photo, kept together with its image (REQ-PHO-06).
    public static let livePhotoCompanionExtension = "mov"

    private let fileSystem: any FileAttributesReading & DirectoryListing
    private let pixels: any ImagePixelReading
    private let flags: any CloudFileFlagReading
    private let ignoreSource: any IgnoreListProviding
    private let homeDirectory: URL
    private let algorithm: PhotoHashAlgorithm
    private let maxDistance: Int

    /// The default root is ~/Pictures; the Photos library inside it is never entered (see `walk`).
    public static func defaultRoots(home: URL) -> [URL] {
        [home.appending(path: "Pictures", directoryHint: .isDirectory)]
    }

    public init(
        fileSystem: any FileAttributesReading & DirectoryListing,
        pixels: any ImagePixelReading,
        flags: any CloudFileFlagReading,
        ignore: any IgnoreListProviding,
        homeDirectory: URL,
        algorithm: PhotoHashAlgorithm = .dhash,
        maxDistance: Int? = nil
    ) {
        self.fileSystem = fileSystem
        self.pixels = pixels
        self.flags = flags
        self.ignoreSource = ignore
        self.homeDirectory = homeDirectory
        self.algorithm = algorithm
        // Conservative defaults: few false groups (REQ-PHO-02); pHash is the stricter opt-in.
        self.maxDistance = maxDistance ?? (algorithm == .phash ? 3 : 5)
    }

    public func find(roots: [URL], minSize: Int64) async -> SimilarPhotoResult {
        let effectiveRoots = roots.isEmpty ? Self.defaultRoots(home: homeDirectory) : roots
        var photos: [SimilarPhoto] = []
        var placeholders: [SimilarPhoto] = []
        var warnings: [String] = []
        let walk = Walk(
            ignore: ignoreSource.current, checker: ProtectedPaths.Checker(homeDirectory: homeDirectory),
            workers: ParallelWalk()
        )
        var seen: Set<String> = []
        var candidates: [Candidate] = []
        for root in effectiveRoots where !Self.isInPackage(root) {
            // A folder that cannot be listed (a drive just pulled out, access refused) is said, not skipped.
            if status(ofRoot: root) == .searched, (try? fileSystem.contentsOfDirectory(at: root)) == nil {
                warnings.append("Skipped \(PathMath.path(of: root)): the folder could not be read")
            }
            let found = walk.workers.run { collect(WalkLocation(root: root), depth: 0, walk: walk) }
            candidates += found.filter { $0.size >= minSize && seen.insert($0.path).inserted }
        }
        // Decoding is nearly all of the search, so several photos are read at once.
        let images = candidates
        let read = walk.workers.run {
            walk.workers.map(images, atDepth: 0) { candidate in
                walk.workers.isCancelled ? nil : reading(candidate)
            }
        }
        for case let reading? in read {
            switch reading {
            case let .photo(photo): photos.append(photo)
            case let .placeholder(photo): placeholders.append(photo)
            case let .unreadable(path): warnings.append("Skipped \(path): unsupported or corrupt image")
            }
        }
        let groups = group(photos)
        // Half a search would look like a whole one.
        if Task.isCancelled { return SimilarPhotoResult() }
        return SimilarPhotoResult(
            groups: groups,
            placeholders: placeholders.sorted { $0.path < $1.path },
            warnings: warnings.sorted()
        )
    }

    /// True for a package and for any folder inside one, such as a folder of a Photos library,
    /// also when a symbolic link leads there.
    static func isInPackage(_ url: URL) -> Bool {
        [url, url.resolvingSymlinksInPath()].contains { spelling in
            spelling.pathComponents.contains { LargeOldFilesScanner.isPackage(URL(filePath: $0)) }
        }
    }

    public func status(ofRoot root: URL) -> PhotoFolderStatus {
        let location = WalkLocation(root: root)
        let checker = ProtectedPaths.Checker(homeDirectory: homeDirectory)
        if !checker.canEnter(location) || PathMath.isInTrash(standardizedPath: location.path) || Self.isInPackage(root) {
            return .offLimits
        }
        if ignoreSource.current.isIgnored(standardizedPath: location.path) { return .ignored }
        return (try? fileSystem.attributes(of: root))?.kind == .directory ? .searched : .missing
    }

    /// Groups photos so that every two in a group are within `maxDistance` (REQ-PHO-02).
    /// Photos with one hash are one entry, so a thousand blank frames cost no comparisons.
    private func group(_ photos: [SimilarPhoto]) -> [SimilarPhotoGroup] {
        let byHash = Dictionary(grouping: photos) { UInt64($0.hash, radix: 16) ?? 0 }
        let distinct = Array(byHash.keys)
        return ImageHashing.clusters(distinct, maxDistance: maxDistance)
            .map { cluster in cluster.flatMap { byHash[distinct[$0]] ?? [] }.sorted { $0.path < $1.path } }
            .filter { $0.count > 1 }
            // Largest first; equal ones by path, so the list is the same on every search.
            .sorted { ($1.count, $0[0].path) < ($0.count, $1[0].path) }
            .map { SimilarPhotoGroup(hash: $0[0].hash, photos: $0) }
    }

    private enum Reading: Sendable {
        case photo(SimilarPhoto)
        case placeholder(SimilarPhoto)
        case unreadable(path: String)
    }

    /// Decodes and hashes one photo, unless its content is not on this disk.
    private func reading(_ candidate: Candidate) -> Reading {
        if flags.isOnlineOnly(candidate.url) {
            // Never downloaded, never compared (REQ-PHO-07).
            return .placeholder(SimilarPhoto(
                path: candidate.path, size: candidate.size, width: 0, height: 0, hash: "", iCloudPlaceholder: true
            ))
        }
        guard let buffer = pixels.pixels(of: candidate.url) else { return .unreadable(path: candidate.path) }
        let hash = algorithm == .phash
            ? ImageHashing.phash(buffer.pixels, width: buffer.width, height: buffer.height)
            : ImageHashing.dhash(buffer.pixels, width: buffer.width, height: buffer.height)
        return .photo(SimilarPhoto(
            path: candidate.path, size: candidate.size, width: buffer.width, height: buffer.height,
            hash: String(hash, radix: 16), iCloudPlaceholder: false,
            livePhotoCompanion: candidate.hasMovie ? livePhotoCompanion(of: candidate.url) : nil,
            freeableSize: candidate.freeable
        ))
    }

    /// The `.mov` sibling of a Live Photo image, when present (kept together, REQ-PHO-06).
    private func livePhotoCompanion(of url: URL) -> String? {
        let companion = url.deletingPathExtension().appendingPathExtension(Self.livePhotoCompanionExtension)
        return (try? fileSystem.attributes(of: companion))?.kind == .file ? PathMath.path(of: companion) : nil
    }

    private struct Candidate: Sendable {
        let url: URL
        /// `PathMath.path(of:)`, taken from the walk, which does not ask the disk for it.
        let path: String
        let size: Int64
        let freeable: Int64
        /// The folder lists a `.mov` of the same name, so asking for the companion is worth it.
        let hasMovie: Bool
    }

    private struct Walk: Sendable {
        let ignore: IgnoreList
        let checker: ProtectedPaths.Checker
        let workers: ParallelWalk
    }

    /// The image files in and below a folder; symlinks never followed, protected and ignored paths
    /// and the Trash skipped. Packages are never opened: a photo moved out of a Photos library would damage the library.
    private func collect(_ location: WalkLocation, depth: Int, walk: Walk) -> [Candidate] {
        guard depth <= Self.maxDepth, !walk.workers.isCancelled, !LargeOldFilesScanner.isPackage(location.url),
              // Read-only walk: protected-as-a-whole folders (~/Pictures…) may be entered; the Cleaner
              // still refuses to move anything protected. Only protected trees (Keychains, Mail…) are skipped.
              walk.checker.canEnter(location), !walk.ignore.isIgnored(standardizedPath: location.path),
              !PathMath.isInTrash(standardizedPath: location.path),
              var entries = try? fileSystem.contentsOfDirectory(at: location.url) else { return [] }
        if location.path == "/" {
            entries.removeAll { DiskIndex.magicFolders.contains(PathMath.path(of: $0)) }
        }
        entries.sort { $0.lastPathComponent < $1.lastPathComponent }
        // Companions are reported with their image, never scanned alone.
        let movies = Set(entries
            .filter { $0.pathExtension.lowercased() == Self.livePhotoCompanionExtension }
            .map { $0.lastPathComponent.lowercased() })
        return walk.workers.map(entries, atDepth: depth) { entry -> [Candidate] in
            guard !walk.workers.isCancelled, let attributes = try? fileSystem.attributes(of: entry) else { return [] }
            switch attributes.kind {
            case .file:
                guard Self.imageExtensions.contains(entry.pathExtension.lowercased()), attributes.size >= 1
                else { return [] }
                let path = location.entry(entry).path
                guard !walk.ignore.isIgnored(standardizedPath: path) else { return [] }
                let movie = "\(entry.deletingPathExtension().lastPathComponent).\(Self.livePhotoCompanionExtension)"
                return [Candidate(
                    url: entry, path: path, size: attributes.size, freeable: attributes.freeable,
                    hasMovie: movies.contains(movie.lowercased())
                )]
            case .directory:
                return collect(location.entry(entry), depth: depth + 1, walk: walk)
            case .symbolicLink, .other:
                return []
            }
        }
        .flatMap(\.self)
    }
}
