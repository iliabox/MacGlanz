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
    /// Overwrites the file with random bytes and removes it, all through ONE open descriptor, so a
    /// path swapped meanwhile is never followed (SPEC-022 REQ-SEC-05). `isAllowed` gets the real path
    /// of the opened file. The default is the plain two-step version, for fakes.
    func shred(at url: URL, passes: Int, isAllowed: (URL) -> Bool) throws
    /// Runs `body` while no other MacGlanz process changes the stores in the folder of `url`
    /// (created when missing). The app, the CLI and the MCP server share these files, so reading a
    /// file and writing it back must happen in here. Throws when another process does not let go.
    /// Never nest two calls for the same folder: the inner one would wait for the outer one.
    func withExclusiveAccess<Value>(to url: URL, _ body: () throws -> Value) throws -> Value
}

extension FileStore {
    public func shred(at url: URL, passes: Int, isAllowed: (URL) -> Bool) throws {
        guard isAllowed(url) else { throw MacGlanzError.protectedPath(url) }
        let attributes = try attributes(of: url)
        guard attributes.kind == .file else { throw MacGlanzError.notRegularFile(url) }
        try overwriteWithRandomData(at: url, size: attributes.size, passes: passes)
        try removeItem(at: url)
    }
}
