// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Read-write file access for the local stores (history, audit log, snapshots, ignore list,
/// policies, approval bridge, Trash moves, shredding). Infrastructure adapters
/// (`FileManagerFileStore`) live outside MacGlanzCore; tests inject in-memory mocks.
public protocol FileStore: FileSystemProviding {
    func exists(_ url: URL) -> Bool
    /// Creates the folder and any missing parents.
    func createDirectory(at url: URL) throws
    /// Creates an empty file unless it already exists.
    func createFileIfMissing(at url: URL) throws
    /// Writes atomically, replacing any previous content.
    func write(_ data: Data, to url: URL) throws
    /// Appends to the end of the file, creating it (and its folder) when missing.
    func append(_ data: Data, to url: URL) throws
    func removeItem(at url: URL) throws
    func moveItem(at source: URL, to destination: URL) throws
    /// Moves an item to the user's Trash and returns where it landed.
    func trashItem(at path: URL) throws -> URL
    /// Overwrites a regular file with random bytes, `passes` times (REQ-SAF-06).
    func overwriteWithRandomData(at url: URL, size: Int64, passes: Int) throws
}
