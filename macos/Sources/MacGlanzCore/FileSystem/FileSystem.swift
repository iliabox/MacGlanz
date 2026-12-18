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
    /// Last change of the content, when known.
    public let modifiedAt: Date?

    public init(kind: Kind, size: Int64 = 0, modifiedAt: Date? = nil) {
        self.kind = kind
        self.size = size
        self.modifiedAt = modifiedAt
    }
}

/// Read-only file-system access, so scanners can be tested without touching real files.
/// Implementations throw `MacGlanzError.notFound` / `.permissionDenied` for those cases.
public protocol FileSystemProviding: Sendable {
    func attributes(of url: URL) throws -> FileAttributes
    func contentsOfDirectory(at url: URL) throws -> [URL]
    func data(contentsOf url: URL) throws -> Data
    /// Gives the content to `body` in order, at most `size` bytes at a time; nothing for an empty file.
    func readChunks(of url: URL, size: Int, _ body: (Data) throws -> Void) throws
    /// Device and inode of the path itself, a symbolic link not followed (SPEC-022 REQ-SEC-03).
    /// `nil` when the file system cannot tell.
    func identity(of url: URL) throws -> FileIdentity?
}

extension FileSystemProviding {
    public func identity(of url: URL) throws -> FileIdentity? { nil }

    /// The identity for a new `ScanItem`; nil when it cannot be read.
    public func identityOrNil(of url: URL) -> FileIdentity? {
        (try? identity(of: url)) ?? nil
    }

    /// For small content and tests: reads everything first. The real file system replaces it.
    public func readChunks(of url: URL, size: Int, _ body: (Data) throws -> Void) throws {
        let data = try data(contentsOf: url)
        for start in stride(from: 0, to: data.count, by: size) {
            try body(data.subdata(in: start..<min(start + size, data.count)))
        }
    }
}
