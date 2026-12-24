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
        "heic", "heif", "jpg", "jpeg", "png", "dng", "cr2", "cr3", "nef", "arw", "orf", "rw2"
    ]
    /// The `.mov` companion of a Live Photo, kept together with its image (REQ-PHO-06).
    public static let livePhotoCompanionExtension = "mov"

    private let fileSystem: any FileSystemProviding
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
        fileSystem: any FileSystemProviding,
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
        var seen: Set<String> = []
        for root in effectiveRoots {
            walk(root, depth: 0, seen: &seen) { url, size in
                let path = PathMath.path(of: url)
                guard size >= minSize else { return }
                if flags.isOnlineOnly(url) {
                    // Never downloaded, never compared (REQ-PHO-07).
                    placeholders.append(SimilarPhoto(
                        path: path, size: size, width: 0, height: 0, hash: "", iCloudPlaceholder: true
                    ))
                    return
                }
                guard let buffer = pixels.pixels(of: url) else {
                    warnings.append("Skipped \(path): unsupported or corrupt image")
                    return
                }
                let hash = algorithm == .phash
                    ? ImageHashing.phash(buffer.pixels, width: buffer.width, height: buffer.height)
                    : ImageHashing.dhash(buffer.pixels, width: buffer.width, height: buffer.height)
                photos.append(SimilarPhoto(
                    path: path, size: size, width: buffer.width, height: buffer.height,
                    hash: String(hash, radix: 16), iCloudPlaceholder: false,
                    livePhotoCompanion: livePhotoCompanion(of: url)
                ))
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

    /// Groups photos whose hashes are within `maxDistance` (union-find over the near hashes).
    /// Photos with one hash are one entry there, so a thousand blank frames cost no comparisons.
    private func group(_ photos: [SimilarPhoto]) -> [SimilarPhotoGroup] {
        let hashes = photos.map { UInt64($0.hash, radix: 16) ?? 0 }
        let distinct = Set(hashes).sorted()
        var parent = Array(distinct.indices)
        func find(_ index: Int) -> Int {
            var root = index
            while parent[root] != root {
                parent[root] = parent[parent[root]]
                root = parent[root]
            }
            return root
        }
        for (first, near) in ImageHashing.neighbours(distinct, maxDistance: maxDistance).enumerated() {
            for second in near { parent[find(first)] = find(second) }
        }
        let position = Dictionary(uniqueKeysWithValues: zip(distinct, distinct.indices))
        var buckets: [Int: [SimilarPhoto]] = [:]
        for (photo, hash) in zip(photos, hashes) {
            buckets[find(position[hash] ?? 0), default: []].append(photo)
        }
        return buckets.values
            .filter { $0.count > 1 }
            .map { SimilarPhotoGroup(hash: $0[0].hash, photos: $0.sorted { $0.path < $1.path }) }
            .sorted { $0.photos.count > $1.photos.count }
    }

    /// The `.mov` sibling of a Live Photo image, when present (kept together, REQ-PHO-06).
    private func livePhotoCompanion(of url: URL) -> String? {
        let companion = url.deletingPathExtension().appendingPathExtension(Self.livePhotoCompanionExtension)
        return (try? fileSystem.attributes(of: companion))?.kind == .file ? PathMath.path(of: companion) : nil
    }

    /// Depth-first walk; symlinks never followed, protected/ignored paths and tiny files skipped.
    /// Packages are never opened: a photo moved out of a Photos library would damage the library.
    private func walk(_ directory: URL, depth: Int, seen: inout Set<String>, visit: (URL, Int64) -> Void) {
        guard depth <= Self.maxDepth, !Task.isCancelled, !LargeOldFilesScanner.isPackage(directory) else { return }
        // Read-only walk: protected-as-a-whole folders (~/Pictures…) may be entered; the Cleaner
        // still refuses to move anything protected. Only protected trees (Keychains, Mail…) are skipped.
        if !ProtectedPaths.canEnter(directory, homeDirectory: homeDirectory)
            || ignoreSource.current.isIgnored(path: directory) { return }
        guard let entries = try? fileSystem.contentsOfDirectory(at: directory) else { return }
        for entry in entries.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            if Task.isCancelled { return }
            guard let attributes = try? fileSystem.attributes(of: entry) else { continue }
            let path = PathMath.path(of: entry)
            switch attributes.kind {
            case .file:
                guard !seen.contains(path), !ignoreSource.current.isIgnored(path: entry) else { continue }
                seen.insert(path)
                let ext = entry.pathExtension.lowercased()
                if Self.imageExtensions.contains(ext), attributes.size >= 1 {
                    visit(entry, attributes.size)
                } else if ext == Self.livePhotoCompanionExtension {
                    continue // companions are reported with their image, never scanned alone
                }
            case .directory:
                walk(entry, depth: depth + 1, seen: &seen, visit: visit)
            case .symbolicLink, .other:
                break
            }
        }
    }
}
