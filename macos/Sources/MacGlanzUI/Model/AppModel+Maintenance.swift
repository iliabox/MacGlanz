// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

public enum MaintenanceResult: Equatable, Sendable {
    case finished(MaintenanceOutcome)
    case failed(exitCode: Int32?)
}

/// Maintenance (SPEC-008 REQ-PRF-02/03, owner decision 1A): MacGlanz runs only the tasks that
/// need no administrator, one at a time; for the others it copies the exact command for the
/// person to run in Terminal. It never gets root.
extension AppModel {
    public func startMaintenance(_ task: MaintenanceTaskID) {
        Task { await runMaintenance(task) }
    }

    public func runMaintenance(_ task: MaintenanceTaskID) async {
        guard let services, task.runsInMacGlanz, runningMaintenance == nil else { return }
        runningMaintenance = task
        defer { runningMaintenance = nil }
        do {
            maintenanceResults[task] = .finished(try await services.maintenance.run(task))
        } catch MaintenanceError.failed(let code, _) {
            maintenanceResults[task] = .failed(exitCode: code)
        } catch {
            maintenanceResults[task] = .failed(exitCode: nil)
        }
    }

    public func copyAdministratorCommand(_ task: MaintenanceTaskID) {
        guard let services, let command = task.administratorCommand else { return }
        services.clipboard.copy(command)
        copiedMaintenanceCommand = task
    }
}
