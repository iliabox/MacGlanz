// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import MacGlanzScan

/// The scan behind `scan` and `plan_clean`.
struct ModuleScan: Sendable {
    let modules: any ScanModuleProviding

    /// A scanner starts from one folder, so every module runs once per root; `merge` drops what two
    /// roots both found.
    func run(names: [String], roots: [URL], minSize: Int64) async throws -> ScanReport {
        var reports: [ScanReport] = []
        for module in names {
            for root in roots.isEmpty ? [nil] : roots.map(Optional.some) {
                guard let scanner = try modules.scanner(for: module, root: root) else {
                    throw MCPError("UNKNOWN_MODULE",
                                   "Unknown module '\(module)'. Modules: \(modules.moduleNames.joined(separator: ", ")).",
                                   code: JSONRPC.invalidParams)
                }
                let context = ScanContext(roots: root.map { [$0] } ?? [], minSize: minSize, trigger: .automatic)
                reports.append(await scanner.scan(context))
            }
        }
        return ScanEngine.merge(reports)
    }
}
