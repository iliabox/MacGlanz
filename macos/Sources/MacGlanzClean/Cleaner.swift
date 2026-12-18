// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// Moves confirmed items to the Trash, records the operation, and undoes it (SPEC-001, SPEC-004).
/// It never deletes anything: permanent deletion exists only in `Shredder` (REQ-SAF-01).
public final class Cleaner: Cleaning {
    private let trash: any TrashService
    private let history: any HistoryStore
    private let fileSystem: any FileSystemProviding
    private let ignoreSource: any IgnoreListProviding
    /// Read on every use, so a path the user ignores counts from the next scan or clean (REQ-SAF-03).
    private var ignore: IgnoreList { ignoreSource.current }
    private let homeDirectory: URL
    private let audit: any AuditLogging
    private let clock: any Clock
    private let restrictions: CleanRestrictions
    private let openFiles: any OpenFileChecking

    public init(
        trash: any TrashService,
        history: any HistoryStore,
        fileSystem: any FileSystemProviding,
        ignore: any IgnoreListProviding = IgnoreList(),
        homeDirectory: URL,
        audit: any AuditLogging = NoAuditLog(),
        clock: any Clock = SystemClock(),
        restrictions: CleanRestrictions = .none,
        openFiles: any OpenFileChecking = NoOpenFileChecking()
    ) {
        self.openFiles = openFiles
        self.restrictions = restrictions
        self.audit = audit
        self.trash = trash
        self.history = history
        self.fileSystem = fileSystem
        self.ignoreSource = ignore
        self.homeDirectory = homeDirectory
        self.clock = clock
    }

    public func clean(_ items: [ScanItem], confirmed: Bool, dryRun: Bool, actor: AuditActor) -> AsyncStream<CleanProgress> {
        AsyncStream { continuation in
            let task = Task { [self] in
                let startedAt = clock.now()
                let id = UUID()
                // SPEC-022 REQ-SEC-07: the admin's dry run holds for every caller, not only the app.
                let forced = restrictions.forceDryRun && !dryRun
                let dryRun = dryRun || restrictions.forceDryRun
                var started = ["operation": id.uuidString, "items": "\(items.count)", "dryRun": "\(dryRun)"]
                if forced { started["managedDryRun"] = "true" }
                log(.cleanStarted, actor, started)
                var results: [CleanResult] = []
                let tmp = await tmpUse(for: items)
                for item in items {
                    let result = process(item, confirmed: confirmed, dryRun: dryRun, tmp: tmp)
                    results.append(result)
                    if !dryRun { log(result, actor) }
                    continuation.yield(.item(result, completed: results.count, total: items.count))
                }
                let operation = CleanOperation(id: id, startedAt: startedAt, finishedAt: clock.now(), dryRun: dryRun, results: results)
                log(.cleanFinished, actor, [
                    "operation": id.uuidString, "moved": "\(operation.movedResults.count)",
                    "freedBytes": "\(operation.movedResults.reduce(0) { $0 + $1.size })", "dryRun": "\(dryRun)"
                ])
                let warnings = record(operation, confirmed: confirmed)
                continuation.yield(.finished(operation, warnings: warnings))
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Puts every moved item back from the Trash; a name collision gets a `-restored` suffix (REQ-SAF-05).
    /// An operation is undone at most once: when anything came back, the history records it,
    /// and a later undo of the same operation restores nothing. If nothing came back, it can be tried again.
    public func undo(_ operation: CleanOperation) async -> [RestoreResult] {
        guard !wasUndone(operation) else { return [] }
        let results = restore(operation)
        log(.undo, .user, [
            "operation": operation.id.uuidString, "restored": "\(results.filter { $0.restoredURL != nil }.count)",
            "failed": "\(results.filter { $0.error != nil }.count)"
        ])
        if results.contains(where: { $0.restoredURL != nil }) {
            // If the history cannot be written, a second undo finds the Trash copies gone and
            // only reports errors; nothing is moved twice.
            try? history.markUndone(id: operation.id, at: clock.now())
        }
        return results
    }

    private func wasUndone(_ operation: CleanOperation) -> Bool {
        if operation.undoneAt != nil { return true }
        return (try? history.operation(id: operation.id))?.flatMap(\.undoneAt) != nil
    }

    private func restore(_ operation: CleanOperation) -> [RestoreResult] {
        operation.movedResults.compactMap { result in
            guard let trashURL = result.trashURL else { return nil }
            guard !ProtectedPaths.isProtected(result.originalPath, homeDirectory: homeDirectory) else {
                return RestoreResult(
                    itemID: result.itemID, originalPath: result.originalPath, restoredURL: nil,
                    error: String(describing: MacGlanzError.protectedPath(result.originalPath))
                )
            }
            do {
                let restored = try trash.restore(trashURL, to: result.originalPath)
                return RestoreResult(itemID: result.itemID, originalPath: result.originalPath, restoredURL: restored, error: nil)
            } catch {
                return RestoreResult(
                    itemID: result.itemID, originalPath: result.originalPath, restoredURL: nil, error: String(describing: error)
                )
            }
        }
    }

    /// SPEC-022 REQ-SEC-04: what is open right now, from ONE pass, when the clean has temporary files.
    /// `nil` inside means the pass failed: those files are then treated as in use.
    private struct TmpUse {
        let inUse: Set<String>?
    }

    private func tmpUse(for items: [ScanItem]) async -> TmpUse? {
        guard items.contains(where: Self.isTmp) else { return nil }
        return TmpUse(inUse: try? await openFiles.inUsePaths().reduce(into: Set<String>()) {
            $0.insert(PathMath.path(of: URL(filePath: $1)))
        })
    }

    private static func isTmp(_ item: ScanItem) -> Bool {
        item.ruleID?.hasPrefix(RuleSet.tmpRuleIDPrefix) == true
    }

    private func process(_ item: ScanItem, confirmed: Bool, dryRun: Bool, tmp: TmpUse?) -> CleanResult {
        if let reason = skipReason(for: item, confirmed: confirmed, dryRun: dryRun, tmp: tmp) {
            return .skipped(item, reason)
        }
        do {
            return .moved(item, to: try trash.moveToTrash(item.path))
        } catch {
            return .failed(item, error: String(describing: error))
        }
    }

    /// Every check runs before any write; a dry run gives the same answers and then stops (REQ-SAF-04).
    private func skipReason(for item: ScanItem, confirmed: Bool, dryRun: Bool, tmp: TmpUse?) -> SkipReason? {
        if !confirmed && !dryRun { return .notConfirmed }
        if Task.isCancelled { return .cancelled }
        // SPEC-021: a file the scan marked in use or recently modified is never moved,
        // even if a stale report is cleaned later.
        if let scanSkip = item.skipReason { return scanSkip }
        if ProtectedPaths.isProtected(item.path, homeDirectory: homeDirectory) { return .protectedPath }
        if ignoreSource.isUnreadable { return .ignoreListUnreadable }
        if ignore.forbidsMoving(item) { return .ignored }
        if PathMath.isInTrash(item.path) { return .alreadyInTrash }
        var modifiedAt: Date?
        do {
            modifiedAt = try fileSystem.attributes(of: item.path).modifiedAt
        } catch MacGlanzError.notFound {
            return .notFound
        } catch {
            // Unreadable metadata is not a reason to skip: the Trash move reports its own error.
        }
        if let changed = recheck(item, modifiedAt: modifiedAt, tmp: tmp) { return changed }
        return dryRun ? .dryRun : nil
    }

    /// SPEC-022 REQ-SEC-03/04: what the scan saw may be hours old, so the path, the file and, for
    /// temporary files, the open-file list are looked at again right before the move.
    private func recheck(_ item: ScanItem, modifiedAt: Date?, tmp: TmpUse?) -> SkipReason? {
        // SPEC-022 REQ-SEC-03: the path must still lead to what was reviewed. A folder above it that
        // became a symbolic link, or a file that is not the one scanned, would move something else.
        if PathMath.hasUnexpectedSymlink(item.path.deletingLastPathComponent()) { return .changedSinceScan }
        if let scanned = item.fileID, (try? fileSystem.identity(of: item.path)) != scanned { return .changedSinceScan }
        if Self.isTmp(item), let tmp {
            // SPEC-022 REQ-SEC-04: the scan's answer is hours old. A file opened or changed since is
            // not cleaned, and when nobody can say what is open, no temporary file is.
            guard let inUse = tmp.inUse, !inUse.contains(PathMath.path(of: item.path)) else { return .inUse }
            if let modifiedAt, clock.now().timeIntervalSince(modifiedAt) < RuleSet.tmpRecentInterval { return .recentlyModified }
        }
        return nil
    }

    /// The audit log (SPEC-014 REQ-AUD-02).
    private func log(_ type: AuditEventType, _ actor: AuditActor, _ details: [String: String]) {
        audit.append(AuditEvent(time: clock.now(), type: type, actor: actor, details: details))
    }

    private func log(_ result: CleanResult, _ actor: AuditActor) {
        var details = ["path": PathMath.path(of: result.originalPath), "size": "\(result.size)"]
        details["ruleID"] = result.ruleID
        switch result.status {
        case .movedToTrash:
            details["trashURL"] = result.trashURL.map { PathMath.path(of: $0) }
            log(.itemMovedToTrash, actor, details)
        case .skipped, .failed:
            details["reason"] = result.skipReason?.rawValue ?? "error"
            details["error"] = result.error
            log(.itemSkipped, actor, details)
        }
    }

    private func record(_ operation: CleanOperation, confirmed: Bool) -> [String] {
        guard confirmed, !operation.dryRun else { return [] }
        do {
            try history.record(operation)
            return []
        } catch {
            return ["History could not be saved: \(String(describing: error))"]
        }
    }
}
