// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// The History screen (SPEC-001 REQ-SAF-05, SPEC-004 REQ-JNK-04): past cleans, newest first,
/// each with Undo. The Cleaner records cleans and undos; this model only reads the store.
extension AppModel {
    /// Reads the history again. A history that cannot be read shows as a warning, not a crash.
    public func loadHistory() {
        guard let services else { return }
        do {
            history = try services.history.operations()
                .filter { !$0.dryRun }
                .sorted { $0.startedAt > $1.startedAt }
        } catch {
            scanWarnings.append(loc("History could not be read."))
        }
        recheckTrash()
    }

    public func canUndo(_ operation: CleanOperation) -> Bool {
        // Reading trashRevision ties the button to Trash re-checks: when the Trash is
        // emptied in Finder, recheckTrash() bumps it and the Undo disappears.
        _ = trashRevision
        return operation.isUndoable && !isCleaning && stillInTrash(operation)
    }

    /// Undo is offered only while at least one moved item is still in the Trash; emptying the
    /// Trash in Finder removes the button, because nothing could be put back anymore.
    private func stillInTrash(_ operation: CleanOperation) -> Bool {
        guard let services else { return true }
        return operation.movedResults.contains { result in
            guard let trashURL = result.trashURL else { return false }
            return services.trashInspector.contains(trashURL)
        }
    }

    public func startUndo(_ operationID: CleanOperation.ID) {
        guard services != nil, !isScanning, !isCleaning else { return }
        Task { await undo(operationID) }
    }

    /// Puts a past clean back from the Trash, then scans again if a scan was shown, so sizes stay true.
    public func undo(_ operationID: CleanOperation.ID) async {
        guard let services, let operation = history.first(where: { $0.id == operationID }), canUndo(operation) else {
            return
        }
        let results = await services.cleaner.undo(operation)
        loadHistory()
        if case .finished(let shown) = cleanPhase, shown.id == operationID {
            cleanPhase = .undone(failures: results.filter { $0.error != nil }.count)
        }
        if case .finished = scanPhase {
            await scan()
        }
        await refreshDiskUsage()
    }
}
