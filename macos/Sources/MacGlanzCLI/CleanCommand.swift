// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// `macglanz-cli clean --report` (SPEC-011 REQ-CLI-03): the GUI's Cleaner, so every SPEC-001 check
/// applies. Nothing moves without `--yes` or a "y" typed at the question; `--dry-run` never moves.
struct CleanCommand {
    struct Dependencies {
        let cleaner: any Cleaning
        let console: any Console
        let readFile: @Sendable (URL) throws -> Data
        let reportStore: (any ReportStore)?
        let restrictions: CleanRestrictions
        let homeDirectory: URL
        let currentDirectory: URL
    }

    let dependencies: Dependencies

    func run(_ options: CleanOptions) async throws -> ExitCode {
        let report = try readReport(options.report)
        guard !report.items.isEmpty else {
            dependencies.console.log("The report lists nothing to clean.\n")
            return .success
        }
        let confirmed = try confirmation(for: report, options)
        if dependencies.restrictions.forceDryRun && !options.dryRun {
            dependencies.console.log(CLIText.managedDryRun)
            return .failure
        }
        if !confirmed && !options.dryRun {
            dependencies.console.log("Nothing was moved.\n")
            return .failure
        }
        var finished: (operation: CleanOperation, warnings: [String])?
        for await event in dependencies.cleaner.clean(report.items, confirmed: confirmed, dryRun: options.dryRun) {
            if case .finished(let operation, let warnings) = event { finished = (operation, warnings) }
        }
        guard let finished else { throw CommandFailure.runtime("Cleaning stopped before it finished.") }
        CLIText.warnings(finished.warnings, to: dependencies.console)
        dependencies.console.write(options.json ? try CLIJSON.encode(finished.operation) : summary(finished.operation))
        return CLIText.exitCode(of: finished.operation, console: dependencies.console)
    }

    /// `--report` takes a report file or a stored report id (SPEC-011 §10).
    private func readReport(_ reference: String) throws -> ScanReport {
        if let id = UUID(uuidString: reference), let reportStore = dependencies.reportStore {
            do {
                if let report = try reportStore.report(id: id) { return report }
            } catch {
                throw CommandFailure.runtime("Could not read the stored reports: \(String(describing: error))")
            }
        }
        let url: URL
        if reference == "~" || reference.hasPrefix("~/") {
            url = reference == "~"
                ? dependencies.homeDirectory
                : dependencies.homeDirectory.appending(path: String(reference.dropFirst(2)), directoryHint: .notDirectory)
        } else {
            url = URL(filePath: reference, directoryHint: .notDirectory, relativeTo: dependencies.currentDirectory).absoluteURL
        }
        do {
            return try CLIJSON.decode(ScanReport.self, from: try dependencies.readFile(url))
        } catch {
            throw CommandFailure.runtime("Could not read the report \(CLIText.path(url)): \(String(describing: error))")
        }
    }

    /// `--yes` answers for scripts; otherwise someone at a terminal has to type "y".
    private func confirmation(for report: ScanReport, _ options: CleanOptions) throws -> Bool {
        if options.dryRun { return false }
        if options.yes { return true }
        let question = "Move \(CLIText.count(report.items.count, "item")) (\(CLIText.size(report.totalBytes))) to the Trash? [y/N] "
        guard let answer = dependencies.console.ask(question) else {
            throw CommandFailure.usage(
                "Nobody can confirm here: add --yes to move the items to the Trash, or --dry-run to only check them."
            )
        }
        return ["y", "yes"].contains(answer.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
    }

    private func summary(_ operation: CleanOperation) -> String {
        let rows = operation.results.map { line(for: $0) + "\n" }.joined()
        if operation.dryRun {
            let would = operation.results.filter { $0.skipReason == .dryRun }
            let bytes = would.reduce(0) { $0 + $1.size }
            return rows + "Would move \(CLIText.count(would.count, "item")) (\(CLIText.size(bytes))) to the Trash.\n"
        }
        let moved = "Moved \(CLIText.count(operation.movedResults.count, "item")) (\(CLIText.size(operation.freedBytes))) to the Trash."
        let undo = operation.isUndoable ? " Undo: macglanz-cli undo \(operation.id.uuidString)" : ""
        return rows + moved + undo + "\n"
    }

    private func line(for result: CleanResult) -> String {
        let path = CLIText.path(result.originalPath)
        switch (result.status, result.skipReason) {
        case (.movedToTrash, _): return "moved       \(path)"
        case (.skipped, .dryRun?): return "would move  \(path)"
        case (.skipped, let reason): return "skipped     \(path) (\(reason?.rawValue ?? "unknown"))"
        case (.failed, _): return "failed      \(path): \(result.error ?? "unknown error")"
        }
    }
}
