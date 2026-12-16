// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import CryptoKit
import Foundation
import MacGlanzCore

/// SHA-256 of a file, read in 1 MiB chunks so memory stays bounded (SPEC-006 REQ-DUP-01).
public struct SHA256Hasher: Hashing {
    public static let chunkSize = 1_048_576

    private let fileSystem: any FileSystemProviding

    public init(fileSystem: any FileSystemProviding) {
        self.fileSystem = fileSystem
    }

    public func hash(_ url: URL) throws -> String {
        let data = try fileSystem.data(contentsOf: url)
        var digest = SHA256()
        var offset = 0
        while offset < data.count {
            let end = min(offset + Self.chunkSize, data.count)
            digest.update(data: data.subdata(in: offset..<end))
            offset = end
        }
        return digest.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
