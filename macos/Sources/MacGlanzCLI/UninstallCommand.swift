// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// `macglanz-cli uninstall <bundle-id>` (SPEC-011 REQ-CLI-04, SPEC-007): lists the app's leftovers,
/// then with `--yes` (or a "y" at the question) moves the app and its leftovers to the Trash
/// through the same Cleaner as `clean`, so every SPEC-001 check applies. As in the app, Apple and
/// system apps stay (SPEC-007 5A) and a running app must be quit first (6A).
struct UninstallCommand {
    let services: CLIServices

    func run(_ options: UninstallOptions) async throws -> ExitCode {
        guard let appIndex = services.appIndex, let leftoverLocator = services.leftoverLocator,
              let runningApps = services.runningApps else {
            throw CommandFailure.runtime("App uninstall is not available in this build.")
        }
        guard let app = appIndex.allApps().first(where: { $0.bundleID.caseInsensitiveCompare(options.bundleID) == .orderedSame }) else {
            throw CommandFailure.runtime("No installed app with bundle id '\(options.bundleID)'.")
        }
        guard !app.isApple, !app.isSystem else {
            throw CommandFailure.runtime("\(app.name) is part of macOS or made by Apple; MacGlanz does not remove it.")
        }
        try ensureNotRunning(app, runningApps)
        let leftovers = leftoverLocator.leftovers(for: app)
        var items = [ScanItem(path: app.path, size: app.size, category: .appLeftovers, ruleID: nil)]
        items += leftovers.map { ScanItem(path: $0.path, size: $0.size, category: .appLeftovers, ruleID: nil) }
        let total = items.reduce(0) { $0 + $1.size }
        services.console.log(
            "\(app.name) (\(app.bundleID)) at \(CLIText.path(app.path)), \(CLIText.size(app.size)); "
                + "\(CLIText.count(leftovers.count, "leftover")):\n"
        )
        for leftover in leftovers {
            services.console.log("  \(CLIText.row(leftover.size, leftover.path))\n")
        }
        if services.restrictions.forceDryRun {
            services.console.log(CLIText.managedDryRun)
            return .failure
        }
        if !options.yes {
            let question = "Move \(app.name) and its leftovers (\(CLIText.size(total))) to the Trash? [y/N] "
            guard let answer = services.console.ask(question) else {
                throw CommandFailure.usage("Nobody can confirm here: add --yes to move the app to the Trash.")
            }
            guard ["y", "yes"].contains(answer.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()) else {
                services.console.log("Nothing was moved.\n")
                return .failure
            }
            // The app may have been opened while the question waited.
            try ensureNotRunning(app, runningApps)
        }
        var finished: (operation: CleanOperation, warnings: [String])?
        for await event in services.cleaner.clean(items, confirmed: true, dryRun: false) {
            if case .finished(let operation, let warnings) = event { finished = (operation, warnings) }
        }
        guard let finished else { throw CommandFailure.runtime("Uninstalling stopped before it finished.") }
        CLIText.warnings(finished.warnings, to: services.console)
        services.console.write(options.json ? try CLIJSON.encode(finished.operation) : summary(finished.operation))
        return CLIText.exitCode(of: finished.operation, console: services.console)
    }

    private func ensureNotRunning(_ app: AppInfo, _ runningApps: any RunningAppControlling) throws {
        if runningApps.isRunning(bundleID: app.bundleID) {
            throw CommandFailure.runtime("\(app.name) is running: quit it first. Nothing was moved.")
        }
    }

    private func summary(_ operation: CleanOperation) -> String {
        let rows = operation.results.map { result in
            let path = CLIText.path(result.originalPath)
            switch result.status {
            case .movedToTrash: return "moved       \(path)\n"
            case .skipped: return "skipped     \(path) (\(result.skipReason?.rawValue ?? "unknown"))\n"
            case .failed: return "failed      \(path): \(result.error ?? "unknown error")\n"
            }
        }.joined()
        return rows + "Moved \(CLIText.count(operation.movedResults.count, "item")) "
            + "(\(CLIText.size(operation.freedBytes))) to the Trash. Undo: macglanz-cli undo \(operation.id.uuidString)\n"
    }
}
