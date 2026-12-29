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
    /// The history file is being read: it can hold many thousand items.
    public internal(set) var isLoading = false
    /// The operation an undo is putting back now.
    public internal(set) var undoing: CleanOperation.ID?
    /// Runs after an undo, with the number of files that could not be put back.
    @ObservationIgnored var didUndo: @MainActor (CleanOperation.ID, Int) async -> Void = { _, _ in }
    /// Cleans with nothing left in the Trash. What left the Trash does not come back, and finding
    /// that out takes a look for every moved file, so each is looked for only until then.
    @ObservationIgnored private var emptied: Set<CleanOperation.ID> = []
    private let session: CleanSession
    private let trash: TrashModel
    private let dependencies: Dependencies?

    init(session: CleanSession, trash: TrashModel, _ dependencies: Dependencies?) {
        self.session = session
        self.trash = trash
        self.dependencies = dependencies
    }

    /// Reads the history again. A history that cannot be read shows as a warning, not a crash.
    public func loadHistory() async {
        guard let dependencies else { return }
        isLoading = true
        defer { isLoading = false }
        let reader = dependencies.history
        let inspector = trash.inspector
        let known = emptied
        do {
            let loaded = try await Task.detached {
                let operations = try reader.operations()
                    .filter { !$0.dryRun }
                    .sorted { $0.startedAt > $1.startedAt }
                let gone = operations.filter { operation in
                    guard let inspector, operation.undoneAt == nil, !known.contains(operation.id) else { return false }
                    return !Self.hasSomethingInTrash(operation, inspector.contains)
                }
                return (operations: operations, gone: gone.map(\.id))
            }.value
            emptied.formUnion(loaded.gone)
            history = loaded.operations
        } catch {
            session.warnings.append(loc("History could not be read."))
        }
        trash.recheckTrash()
    }

    public func canUndo(_ operation: CleanOperation) -> Bool {
        // Reading trashRevision ties the button to Trash re-checks: when the Trash is
        // emptied in Finder, recheckTrash() bumps it and the Undo disappears.
        _ = trash.trashRevision
        return operation.isUndoable && undoing == nil && !session.isCleaning && stillInTrash(operation)
    }

    /// Undo is offered only while at least one moved item is still in the Trash; emptying the
    /// Trash in Finder removes the button, because nothing could be put back anymore.
    private func stillInTrash(_ operation: CleanOperation) -> Bool {
        guard !emptied.contains(operation.id) else { return false }
        let found = Self.hasSomethingInTrash(operation, trash.contains)
        if !found { emptied.insert(operation.id) }
        return found
    }

    private nonisolated static func hasSomethingInTrash(_ operation: CleanOperation, _ contains: (URL) -> Bool) -> Bool {
        operation.results.contains { result in
            guard result.status == .movedToTrash, let trashURL = result.trashURL else { return false }
            return contains(trashURL)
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
        undoing = operationID
        defer { undoing = nil }
        let results = await dependencies.cleaner.undo(operation)
        await loadHistory()
        await didUndo(operationID, results.filter { $0.error != nil }.count)
    }
}
