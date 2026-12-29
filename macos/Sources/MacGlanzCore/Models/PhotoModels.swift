// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// One photo found by the similar-photos finder (SPEC-017 §4).
public struct SimilarPhoto: Sendable, Equatable, Codable {
    public let path: String
    /// What the file takes on disk.
    public let size: Int64
    /// What removing it is sure to free: less for a clone or a file with other hard links.
    public let freeableSize: Int64
    public let width: Int
    public let height: Int
    /// The perceptual hash (dHash by default, pHash when opted in).
    public let hash: String
    /// True for iCloud-only placeholders: listed as "not downloaded", never fetched (REQ-PHO-07).
    public let iCloudPlaceholder: Bool
    /// The `.mov` companion of a Live Photo (REQ-PHO-06): kept together with its image; nil otherwise.
    public let livePhotoCompanion: String?

    public init(
        path: String, size: Int64, width: Int, height: Int, hash: String,
        iCloudPlaceholder: Bool, livePhotoCompanion: String? = nil, freeableSize: Int64? = nil
    ) {
        self.freeableSize = freeableSize ?? size
        self.path = path
        self.size = size
        self.width = width
        self.height = height
        self.hash = hash
        self.iCloudPlaceholder = iCloudPlaceholder
        self.livePhotoCompanion = livePhotoCompanion
    }
}

/// One group of near-identical photos; the person picks the kept copy, never the app (REQ-PHO-03).
public struct SimilarPhotoGroup: Sendable, Equatable, Codable, Identifiable {
    public let hash: String
    public let photos: [SimilarPhoto]

    public init(hash: String, photos: [SimilarPhoto]) {
        self.hash = hash
        self.photos = photos
    }

    public var id: String { hash }
}

/// The finder's result (SPEC-017 §5).
public struct SimilarPhotoResult: Sendable, Equatable, Codable {
    /// Groups with at least two photos.
    public let groups: [SimilarPhotoGroup]
    /// iCloud placeholders: listed as "not downloaded", never compared (REQ-PHO-07).
    public let placeholders: [SimilarPhoto]
    public let warnings: [String]

    public init(groups: [SimilarPhotoGroup] = [], placeholders: [SimilarPhoto] = [], warnings: [String] = []) {
        self.groups = groups
        self.placeholders = placeholders
        self.warnings = warnings
    }
}

/// Whether a folder chosen for Similar Photos would be searched now, and if not, why.
public enum PhotoFolderStatus: Sendable, Equatable {
    case searched
    /// Deleted, moved or on a drive that is not connected.
    case missing
    /// On the person's ignore list (REQ-SAF-03).
    case ignored
    /// A protected place, the Trash, or a photo library and what is inside one.
    case offLimits
}

/// Finds near-identical photos under the given roots (SPEC-017 §5). Read-only; never uploads.
public protocol SimilarPhotoFinding: Sendable {
    func find(roots: [URL], minSize: Int64) async -> SimilarPhotoResult
    func status(ofRoot root: URL) -> PhotoFolderStatus
}

/// The perceptual hash algorithm: dHash by default, pHash as a
/// stricter opt-in.
public enum PhotoHashAlgorithm: String, Sendable, Codable, CaseIterable {
    case dhash
    case phash
}

/// A decoded image: RGBA bytes (4 per pixel), width and height.
public struct PixelBuffer: Sendable, Equatable {
    public let pixels: [UInt8]
    public let width: Int
    public let height: Int

    public init(pixels: [UInt8], width: Int, height: Int) {
        self.pixels = pixels
        self.width = width
        self.height = height
    }
}

/// Decodes an image file into a pixel buffer, so the hash functions stay pure. Returns nil for
/// unsupported formats and corrupt files — those are skipped with a warning, never guessed
/// (REQ-PHO-05).
public protocol ImagePixelReading: Sendable {
    /// The decoded RGBA buffer; nil when the file cannot be decoded.
    func pixels(of url: URL) -> PixelBuffer?
}
