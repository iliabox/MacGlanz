// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import Observation

/// The History screen: past cleans and putting one back.
@MainActor
@Observable
public final class HistoryModel {
    struct Dependencies {
        let history: any HistoryReading
        let cleaner: any Cleaning
    }

    /// Past clean operations, newest first.
    public internal(set) var history: [CleanOperation] = []
    /// Runs after an undo, with the number of files that could not be put back.
    @ObservationIgnored var didUndo: @MainActor (CleanOperation.ID, Int) async -> Void = { _, _ in }
    private let session: CleanSession
    private let trash: TrashModel
    private let dependencies: Dependencies?

    init(session: CleanSession, trash: TrashModel, _ dependencies: Dependencies?) {
        self.session = session
        self.trash = trash
        self.dependencies = dependencies
    }

    /// Reads the history again. A history that cannot be read shows as a warning, not a crash.
    public func loadHistory() {
        guard let dependencies else { return }
        do {
            history = try dependencies.history.operations()
                .filter { !$0.dryRun }
                .sorted { $0.startedAt > $1.startedAt }
        } catch {
            session.warnings.append(loc("History could not be read."))
        }
        trash.recheckTrash()
    }

    public func canUndo(_ operation: CleanOperation) -> Bool {
        // Reading trashRevision ties the button to Trash re-checks: when the Trash is
        // emptied in Finder, recheckTrash() bumps it and the Undo disappears.
        _ = trash.trashRevision
        return operation.isUndoable && !session.isCleaning && stillInTrash(operation)
    }

    /// Undo is offered only while at least one moved item is still in the Trash; emptying the
    /// Trash in Finder removes the button, because nothing could be put back anymore.
    private func stillInTrash(_ operation: CleanOperation) -> Bool {
        operation.movedResults.contains { result in
            guard let trashURL = result.trashURL else { return false }
            return trash.contains(trashURL)
        }
    }

    public func startUndo(_ operationID: CleanOperation.ID) {
        guard session.canStart else { return }
        Task { await undo(operationID) }
    }

    /// Puts a past clean back from the Trash, then scans again if a scan was shown, so sizes stay true.
    public func undo(_ operationID: CleanOperation.ID) async {
        guard let dependencies, let operation = history.first(where: { $0.id == operationID }), canUndo(operation) else {
            return
        }
        let results = await dependencies.cleaner.undo(operation)
        loadHistory()
        await didUndo(operationID, results.filter { $0.error != nil }.count)
    }
}
