// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

public enum CleanStatus: String, Codable, Sendable {
    case movedToTrash
    case skipped
    case failed
}

/// Why the Cleaner left an item where it was.
public enum SkipReason: String, Codable, Sendable {
    /// The caller did not pass the user's confirmation (REQ-JNK-04).
    case notConfirmed
    /// Dry run: everything was checked, nothing was moved (REQ-SAF-04).
    case dryRun
    case protectedPath
    case ignored
    /// The ignore list cannot be read, so the item may be one the person wants kept (REQ-SAF-03).
    case ignoreListUnreadable
    case notFound
    case alreadyInTrash
    case cancelled
    /// SPEC-021: the file is open by a process (one `lsof` pass said so); never offered.
    case inUse
    /// SPEC-021: the file was modified within the last hour; never offered.
    case recentlyModified
    /// SPEC-022 REQ-SEC-03: the path now leads somewhere else than when it was scanned (a folder
    /// above it became a symbolic link, or the file was replaced).
    case changedSinceScan
}

/// What happened to one item (SPEC-001 §4).
public struct CleanResult: Identifiable, Codable, Sendable, Equatable {
    public let itemID: UUID
    public let originalPath: URL
    public let size: Int64
    public let ruleID: String?
    public let status: CleanStatus
    public let skipReason: SkipReason?
    public let trashURL: URL?
    public let error: String?

    public var id: UUID { itemID }

    public static func moved(_ item: ScanItem, to trashURL: URL) -> CleanResult {
        CleanResult(item, status: .movedToTrash, skipReason: nil, trashURL: trashURL, error: nil)
    }

    public static func skipped(_ item: ScanItem, _ reason: SkipReason) -> CleanResult {
        CleanResult(item, status: .skipped, skipReason: reason, trashURL: nil, error: nil)
    }

    public static func failed(_ item: ScanItem, error: String) -> CleanResult {
        CleanResult(item, status: .failed, skipReason: nil, trashURL: nil, error: error)
    }

    private init(_ item: ScanItem, status: CleanStatus, skipReason: SkipReason?, trashURL: URL?, error: String?) {
        self.itemID = item.id
        self.originalPath = item.path
        self.size = item.size
        self.ruleID = item.ruleID
        self.status = status
        self.skipReason = skipReason
        self.trashURL = trashURL
        self.error = error
    }
}

/// One clean run, stored in the history so it can be undone (REQ-SAF-05).
public struct CleanOperation: Identifiable, Codable, Sendable, Equatable {
    public let id: UUID
    public let startedAt: Date
    public let finishedAt: Date
    public let dryRun: Bool
    public let results: [CleanResult]
    /// When the operation was undone; nil while it can still be undone. Missing in files
    /// written before undo was recorded, which decode as nil.
    public let undoneAt: Date?

    public init(
        id: UUID = UUID(), startedAt: Date, finishedAt: Date, dryRun: Bool, results: [CleanResult], undoneAt: Date? = nil
    ) {
        self.id = id
        self.startedAt = startedAt
        self.finishedAt = finishedAt
        self.dryRun = dryRun
        self.results = results
        self.undoneAt = undoneAt
    }

    public var movedResults: [CleanResult] { results.filter { $0.status == .movedToTrash } }

    public var freedBytes: Int64 { movedResults.reduce(0) { $0 + $1.size } }

    /// Nothing was moved because the ignore list cannot be read.
    public var isBlockedByIgnoreList: Bool {
        movedResults.isEmpty && results.contains { $0.skipReason == .ignoreListUnreadable }
    }

    public var hasProblems: Bool { results.contains { $0.status != .movedToTrash } }

    /// True while something it moved can still be put back: not undone yet and not a dry run.
    public var isUndoable: Bool { undoneAt == nil && !dryRun && results.contains { $0.status == .movedToTrash } }

    public func markedUndone(at date: Date) -> CleanOperation {
        CleanOperation(id: id, startedAt: startedAt, finishedAt: finishedAt, dryRun: dryRun, results: results, undoneAt: date)
    }
}

/// Streamed while cleaning: one event per item, then the finished operation.
public enum CleanProgress: Sendable {
    case item(CleanResult, completed: Int, total: Int)
    case finished(CleanOperation, warnings: [String])
}

/// Outcome of putting one item back from the Trash.
public struct RestoreResult: Codable, Sendable, Equatable {
    public let itemID: UUID
    public let originalPath: URL
    public let restoredURL: URL?
    public let error: String?

    public init(itemID: UUID, originalPath: URL, restoredURL: URL?, error: String?) {
        self.itemID = itemID
        self.originalPath = originalPath
        self.restoredURL = restoredURL
        self.error = error
    }
}

/// Moves items to the Trash and back. Never deletes (REQ-SAF-01).
public protocol TrashService: Sendable {
    /// Returns the item's URL inside the Trash.
    func moveToTrash(_ path: URL) throws -> URL
    /// Returns where the item was put back (a `-restored` name on collision).
    @discardableResult
    func restore(_ trashURL: URL, to destination: URL) throws -> URL
}

/// The clean history as it is read: the History screen, the CLI and the agent's tools.
public protocol HistoryReading: Sendable {
    func operations() throws -> [CleanOperation]
    func operation(id: UUID) throws -> CleanOperation?
}

/// Writing the clean history: only what cleans and undoes does it.
public protocol HistoryRecording: Sendable {
    func record(_ operation: CleanOperation) throws
    /// Records that the operation was undone so it is never undone twice. An unknown id changes nothing.
    func markUndone(id: UUID, at date: Date) throws
}

/// Where clean operations are recorded for undo (SPEC-004 §5).
public protocol HistoryStore: HistoryReading, HistoryRecording {}

/// The Cleaner as the UI sees it (SPEC-001 §5).
public protocol Cleaning: Sendable {
    /// Nothing is moved unless `confirmed` is true; `dryRun` checks everything and moves nothing.
    /// `actor` says who caused it, for the audit log (SPEC-014).
    func clean(_ items: [ScanItem], confirmed: Bool, dryRun: Bool, actor: AuditActor) -> AsyncStream<CleanProgress>
    func undo(_ operation: CleanOperation) async -> [RestoreResult]
}

extension Cleaning {
    /// A clean the person asked for.
    public func clean(_ items: [ScanItem], confirmed: Bool, dryRun: Bool) -> AsyncStream<CleanProgress> {
        clean(items, confirmed: confirmed, dryRun: dryRun, actor: .user)
    }
}

/// Permanent deletion of one file (SPEC-001 REQ-SAF-06): the one way around the Trash.
public protocol FileShredding: Sendable {
    func shred(_ path: URL) throws
}
