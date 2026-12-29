// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// Opt-in permanent deletion of one file (REQ-SAF-06): overwrite with random data, then remove.
/// The only place in MacGlanz that deletes without the Trash. On SSDs and APFS the overwrite
/// cannot guarantee that old blocks are gone; the UI must say so before calling this.
public struct Shredder: Sendable {
    private let store: any FileAttributesReading & SecureErasing
    private let homeDirectory: URL

    public init(store: any FileAttributesReading & SecureErasing, homeDirectory: URL) {
        self.store = store
        self.homeDirectory = homeDirectory
    }

    public func shred(_ path: URL, passes: Int = 1) throws {
        guard !ProtectedPaths.isProtected(path, homeDirectory: homeDirectory) else {
            throw MacGlanzError.protectedPath(path)
        }
        let attributes: FileAttributes
        do {
            attributes = try store.attributes(of: path)
        } catch {
            throw MacGlanzError.notFound(path)
        }
        guard attributes.kind == .file else {
            throw MacGlanzError.notRegularFile(path)
        }
        // One descriptor does the rest (SPEC-022 REQ-SEC-05); the protected check runs again on the
        // real path of the file that was opened.
        try store.shred(at: path, passes: passes) { !ProtectedPaths.isProtected($0, homeDirectory: homeDirectory) }
    }
}

extension Shredder: FileShredding {
    /// One pass: on SSDs more passes add wear, not safety.
    public func shred(_ path: URL) throws {
        try shred(path, passes: 1)
    }
}
