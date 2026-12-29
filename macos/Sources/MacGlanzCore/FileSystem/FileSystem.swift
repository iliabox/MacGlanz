// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// What a scanner needs to know about one path. Symbolic links are never followed.
public struct FileAttributes: Sendable, Equatable {
    public enum Kind: Sendable, Equatable {
        case file
        case directory
        case symbolicLink
        case other
    }

    public let kind: Kind
    /// Bytes taken on disk for a regular file, 0 for anything else.
    public let size: Int64
    /// How much of `size` removing this name is sure to free: less for a file that shares blocks
    /// with a clone, none for one with other hard links (SPEC-006 REQ-DUP-07).
    public let freeable: Int64
    /// Length of the content. More than `size` for a file whose content is not on this disk.
    public let logicalSize: Int64
    /// Last change of the content, when known.
    public let modifiedAt: Date?
    /// A folder where another disk is mounted.
    public let isVolume: Bool

    public init(kind: Kind, size: Int64 = 0, modifiedAt: Date? = nil, isVolume: Bool = false,
                logicalSize: Int64? = nil, freeable: Int64? = nil) {
        self.kind = kind
        self.size = size
        self.freeable = min(size, max(0, freeable ?? size))
        self.logicalSize = logicalSize ?? size
        self.modifiedAt = modifiedAt
        self.isVolume = isVolume
    }
}

/// What a path is: its kind, size and date.
public protocol FileAttributesReading: Sendable {
    func attributes(of url: URL) throws -> FileAttributes
}

/// What a folder holds.
public protocol DirectoryListing: Sendable {
    func contentsOfDirectory(at url: URL) throws -> [URL]
}

/// The whole content of a file.
public protocol FileDataReading: Sendable {
    func data(contentsOf url: URL) throws -> Data
}

/// The content of a file a piece at a time, for files too large to hold.
public protocol ChunkedFileReading: Sendable {
    /// Gives the content to `body` in order, at most `size` bytes at a time; nothing for an empty file.
    func readChunks(of url: URL, size: Int, _ body: (Data) throws -> Void) throws
    /// The first `length` bytes followed by the last `length`; a shorter file gives all it has twice.
    func readEnds(of url: URL, length: Int) throws -> Data
    /// False where reading several files at once is slower than one after another.
    func readsSeveralAtOnce(under url: URL) -> Bool
}

extension ChunkedFileReading {
    public func readsSeveralAtOnce(under url: URL) -> Bool { true }

    /// Reads the whole file; a reader that can jump to the end does better.
    public func readEnds(of url: URL, length: Int) throws -> Data {
        var head = Data()
        var tail = Data()
        try readChunks(of: url, size: max(1, length)) { chunk in
            if head.count < length { head.append(chunk.prefix(length - head.count)) }
            tail.append(chunk)
            tail = Data(tail.suffix(length))
        }
        return head + tail
    }
}

/// Which file a path is, whatever it is called.
public protocol FileIdentityReading: Sendable {
    /// Device and inode of the path itself, a symbolic link not followed (SPEC-022 REQ-SEC-03).
    /// `nil` when the file system cannot tell.
    func identity(of url: URL) throws -> FileIdentity?
}

/// The data a file holds on disk, the same for clones of one another.
public struct CloneIdentity: Hashable, Sendable {
    public let device: Int64
    public let id: UInt64

    public init(device: Int64, id: UInt64) {
        self.device = device
        self.id = id
    }
}

/// What files share on disk: APFS clones and hard links (SPEC-006 REQ-DUP-07, REQ-DUP-08).
public protocol CloneReading: Sendable {
    /// Removing this name of the file frees at least this much; nil when it frees the whole file.
    func freeableLimit(of url: URL) -> Int64?
    /// Equal only for files proven to have the same contents; nil when nothing is proven.
    func cloneIdentity(of url: URL) -> CloneIdentity?
}

extension CloneReading {
    /// Knows of nothing shared.
    public func freeableLimit(of url: URL) -> Int64? { nil }
    public func cloneIdentity(of url: URL) -> CloneIdentity? { nil }
}

/// Read-only file-system access, so scanners can be tested without touching real files.
/// Implementations throw `MacGlanzError.notFound` / `.permissionDenied` for those cases.
/// A class that needs only some of this asks for those roles.
public protocol FileSystemProviding: FileAttributesReading, DirectoryListing, FileDataReading,
    ChunkedFileReading, FileIdentityReading, CloneReading {}

extension FileIdentityReading {
    /// The identity for a new `ScanItem`; nil when it cannot be read.
    public func identityOrNil(of url: URL) -> FileIdentity? {
        (try? identity(of: url)) ?? nil
    }
}
