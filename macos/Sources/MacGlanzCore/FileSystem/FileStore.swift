// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Whether something is at a path.
public protocol FileExistenceChecking: Sendable {
    func exists(_ url: URL) -> Bool
}

/// Changes to MacGlanz's own files.
public protocol FileWriting: FileExistenceChecking {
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
}

/// The way to the user's Trash.
public protocol TrashMoving: Sendable {
    /// Moves an item to the user's Trash and returns where it landed.
    func trashItem(at path: URL) throws -> URL
}

/// Overwriting a file so that it cannot be read back.
public protocol SecureErasing: Sendable {
    /// Overwrites the file with random bytes and removes it, all through ONE open descriptor, so a
    /// path swapped meanwhile is never followed (SPEC-022 REQ-SEC-05). `isAllowed` gets the real path
    /// of the opened file.
    func shred(at url: URL, passes: Int, isAllowed: (URL) -> Bool) throws
}

/// One writer at a time for files that several MacGlanz programs share.
public protocol ExclusiveAccessing: Sendable {
    /// Runs `body` while no other MacGlanz process changes the stores in the folder of `url`
    /// (created when missing). The app, the CLI and the MCP server share these files, so reading a
    /// file and writing it back must happen in here. Throws when another process does not let go.
    /// Never nest two calls for the same folder: the inner one would wait for the outer one.
    func withExclusiveAccess<Value>(to url: URL, _ body: () throws -> Value) throws -> Value
}

/// A file that is read and written back by the app, the CLI and the MCP server.
public typealias SharedFileAccess = ExclusiveAccessing & FileSystemProviding & FileWriting

/// Everything a disk does. Only the composition and the adapters need all of it; a consumer asks
/// for the parts it uses.
public protocol FileStore: ExclusiveAccessing, FileSystemProviding, FileWriting, SecureErasing, TrashMoving {}
