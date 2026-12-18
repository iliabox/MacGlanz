// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Errors shared by every module (SPEC-001 §5).
public enum MacGlanzError: Error, Equatable, Sendable {
    /// The path is under a protected system prefix (REQ-SAF-02); nothing was written.
    case protectedPath(URL)
    case notFound(URL)
    case permissionDenied(URL)
    /// The item could not be moved to the Trash and stays where it was.
    case trashFailed(URL, underlying: String)
    case restoreFailed(URL, underlying: String)
    /// The Shredder only works on regular files, never on folders or symbolic links.
    case notRegularFile(URL)
    /// SPEC-022 REQ-SEC-05: the file has another name too; overwriting it would damage that one.
    case hardLinked(URL)
    /// SPEC-022 REQ-SEC-05: the file is far larger than the disk space it uses; overwriting it all would fill the disk.
    case sparseFile(URL)
    /// SPEC-022 REQ-SEC-05: the path no longer leads to the file that was opened; nothing was removed.
    case changedSinceCheck(URL)
    /// The OS refused to evict the local copy of a cloud item (e.g. file in use); the file stays (SPEC-018 §6).
    case evictFailed(URL, underlying: String)
}

/// Rule files fail loudly at load time (REQ-RUL-04).
public enum RuleError: Error, Equatable, Sendable {
    case invalidFile(source: String, reason: String)
    case invalidRule(id: String, reason: String)
    case duplicateID(String)
}
