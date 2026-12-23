// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// `macglanz-cli scan` (SPEC-011 REQ-CLI-02): read only, a `ScanReport` on stdout.
struct ScanCommand {
    struct Dependencies {
        let modules: any ScanModuleProviding
        let console: any Console
        let reportStore: (any ReportStore)?
    }

    let dependencies: Dependencies

    func run(_ options: ScanOptions) async throws -> ExitCode {
        let scanner: any Scanning
        do {
            guard let found = try dependencies.modules.scanner(for: options.module, root: options.root) else {
                let names = dependencies.modules.moduleNames.joined(separator: ", ")
                throw CommandFailure.usage("Unknown module '\(options.module)'. Modules: \(names).")
            }
            scanner = found
        } catch let failure as CommandFailure {
            throw failure
        } catch {
            throw CommandFailure.runtime("The '\(options.module)' module could not start: \(String(describing: error))")
        }
        let context = ScanContext(roots: [], minSize: options.minSize, trigger: .user)
        let report = await scanner.scan(context)
        // Every report is stored, so 'clean --report <id>' can reference it (SPEC-011 §10).
        if let reportStore = dependencies.reportStore {
            do {
                let id = try reportStore.save(report)
                dependencies.console.log("Report stored as \(id.uuidString)\n")
            } catch {
                dependencies.console.log("warning: the report could not be stored: \(String(describing: error))\n")
            }
        }
        // Partial results are still a success (SPEC-011 §6); the warnings say what was left out.
        // --strict turns them into exit 1 (missing Full Disk Access, …).
        CLIText.warnings(report.warnings, to: dependencies.console)
        dependencies.console.write(options.json ? try CLIJSON.encode(report) : table(report))
        return options.strict && !report.warnings.isEmpty ? .failure : .success
    }

    private func table(_ report: ScanReport) -> String {
        let rows = report.items.map { CLIText.row($0.size, $0.path) + "\n" }
        return rows.joined() + "\(CLIText.count(report.items.count, "item")), \(CLIText.size(report.totalBytes))\n"
    }
}
