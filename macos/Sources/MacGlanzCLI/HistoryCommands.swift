// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// `macglanz-cli history` (SPEC-011 REQ-CLI-05): the same history as the app, newest first.
struct HistoryCommand {
    struct Dependencies {
        let history: any HistoryReading
        let console: any Console
    }

    let dependencies: Dependencies

    func run(json: Bool) throws -> ExitCode {
        let operations: [CleanOperation]
        do {
            operations = try dependencies.history.operations().sorted { $0.startedAt > $1.startedAt }
        } catch {
            throw CommandFailure.runtime("Could not read the history: \(String(describing: error))")
        }
        if json {
            dependencies.console.write(try CLIJSON.encode(operations))
        } else if operations.isEmpty {
            dependencies.console.log("No clean operations yet.\n")
        } else {
            dependencies.console.write(operations.map { line(for: $0) + "\n" }.joined())
        }
        return .success
    }

    private func line(for operation: CleanOperation) -> String {
        let fields = [
            operation.id.uuidString, CLIText.date(operation.startedAt),
            CLIText.count(operation.movedResults.count, "item"), CLIText.size(operation.freedBytes)
        ]
        return fields.joined(separator: "  ") + (operation.undoneAt == nil ? "" : "  undone")
    }
}

/// `macglanz-cli undo <op-id>` (SPEC-011 REQ-CLI-05, SPEC-001 REQ-SAF-05): puts items back from the Trash.
struct UndoCommand {
    struct Dependencies {
        let cleaner: any Cleaning
        let history: any HistoryReading
        let console: any Console
    }

    let dependencies: Dependencies

    func run(_ id: UUID, json: Bool) async throws -> ExitCode {
        let found: CleanOperation?
        do {
            found = try dependencies.history.operation(id: id)
        } catch {
            throw CommandFailure.runtime("Could not read the history: \(String(describing: error))")
        }
        guard let operation = found else {
            throw CommandFailure.runtime("Operation \(id.uuidString) is not in the history.")
        }
        guard operation.isUndoable else {
            throw CommandFailure.runtime(
                "Operation \(id.uuidString) cannot be undone: it was undone already or moved nothing."
            )
        }
        let results = await dependencies.cleaner.undo(operation)
        dependencies.console.write(json ? try CLIJSON.encode(results) : summary(results))
        let restoredAll = !results.isEmpty && results.allSatisfy { $0.restoredURL != nil }
        return restoredAll ? .success : .failure
    }

    private func summary(_ results: [RestoreResult]) -> String {
        let rows = results.map { result in
            let path = CLIText.path(result.originalPath)
            if let restored = result.restoredURL { return "restored  \(CLIText.path(restored))\n" }
            return "failed    \(path): \(result.error ?? "unknown error")\n"
        }
        let restored = results.filter { $0.restoredURL != nil }.count
        return rows.joined() + "Restored \(CLIText.count(restored, "item")).\n"
    }
}
