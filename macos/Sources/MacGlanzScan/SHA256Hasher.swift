// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import CryptoKit
import Foundation
import MacGlanzCore

/// SHA-256 of a file, read in 1 MiB chunks so memory stays bounded (SPEC-006 REQ-DUP-01).
public struct SHA256Hasher: Hashing {
    public static let chunkSize = 1_048_576
    /// How much of each end of a file its fingerprint takes.
    public static let endSize = 65_536

    private let fileSystem: any ChunkedFileReading

    public init(fileSystem: any ChunkedFileReading) {
        self.fileSystem = fileSystem
    }

    public func hash(_ url: URL) throws -> String {
        var digest = SHA256()
        try fileSystem.readChunks(of: url, size: Self.chunkSize) { digest.update(data: $0) }
        return Self.hex(digest.finalize())
    }

    public func fingerprint(_ url: URL) throws -> String {
        Self.hex(SHA256.hash(data: try fileSystem.readEnds(of: url, length: Self.endSize)))
    }

    public func readsSeveralAtOnce(under url: URL) -> Bool {
        fileSystem.readsSeveralAtOnce(under: url)
    }

    private static func hex(_ digest: SHA256.Digest) -> String {
        digest.map { String(format: "%02x", $0) }.joined()
    }
}
