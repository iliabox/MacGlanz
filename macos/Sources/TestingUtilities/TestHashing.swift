// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import Synchronization

/// Hashes from a table of path → hash; a path not in the table cannot be read.
public final class FakeHasher: Hashing {
    private let hashes: [String: String]
    private let hashed = Mutex<[String]>([])

    public init(_ hashes: [String: String]) {
        self.hashes = hashes
    }

    /// Every path hashed so far.
    public var hashedPaths: [String] { hashed.withLock { $0 } }

    public func hash(_ url: URL) throws -> String {
        let path = PathMath.path(of: url)
        hashed.withLock { $0.append(path) }
        guard let hash = hashes[path] else { throw MacGlanzError.permissionDenied(url) }
        return hash
    }
}

/// Returns a fixed result and counts the searches.
public final class StubDuplicateFinder: DuplicateFinding {
    private let result: DuplicateResult
    private let count = Mutex(0)

    public init(_ result: DuplicateResult) {
        self.result = result
    }

    public var calls: Int { count.withLock { $0 } }

    public func findDuplicates(
        _ context: ScanContext, progress: @escaping @Sendable (Double) -> Void
    ) async -> DuplicateResult {
        count.withLock { $0 += 1 }
        progress(1)
        return result
    }
}
