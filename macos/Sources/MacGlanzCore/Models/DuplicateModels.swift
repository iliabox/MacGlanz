// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// The content hash of a file (SPEC-006 REQ-DUP-05).
public protocol Hashing: Sendable {
    func hash(_ url: URL) throws -> String
    /// Something cheap that is equal for equal files, to tell most others apart without reading them whole.
    func fingerprint(_ url: URL) throws -> String
    /// False where the files below `url` are better read one after another.
    func readsSeveralAtOnce(under url: URL) -> Bool
}

extension Hashing {
    /// Tells nothing apart.
    public func fingerprint(_ url: URL) throws -> String { "" }
    public func readsSeveralAtOnce(under url: URL) -> Bool { true }
}

/// Finds groups of files with the same content (SPEC-006).
public protocol DuplicateFinding: Sendable {
    func findDuplicates(_ context: ScanContext, progress: @escaping @Sendable (Double) -> Void) async -> DuplicateResult
}

/// Files with the same content (SPEC-006 §4). `original` is kept; only `copies` are offered.
public struct DuplicateGroup: Identifiable, Sendable, Equatable {
    public let hash: String
    public let size: Int64
    public let original: URL
    public let copies: [URL]
    /// The files, the original among them, that free less than `size`: they share their space on
    /// disk (REQ-DUP-07).
    public let sharing: [URL: Int64]

    public init(hash: String, size: Int64, original: URL, copies: [URL], sharing: [URL: Int64] = [:]) {
        self.hash = hash
        self.size = size
        self.original = original
        self.copies = copies
        self.sharing = sharing
    }

    public var id: String { hash }

    /// Removing this file of the group frees at least this much.
    public func freeableBytes(of file: URL) -> Int64 { sharing[file] ?? size }

    /// Space freed at least if every copy goes, the original staying.
    public var reclaimableBytes: Int64 { copies.reduce(0) { $0 + freeableBytes(of: $1) } }
}

/// The groups found and what could not be read.
public struct DuplicateResult: Sendable, Equatable {
    public let groups: [DuplicateGroup]
    public let warnings: [String]

    public init(groups: [DuplicateGroup], warnings: [String]) {
        self.groups = groups
        self.warnings = warnings
    }
}
