// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import MacGlanzCore

extension AppModel {
    public func cleanActionTitle(dryRun: Bool) -> String {
        dryRun ? loc("Check") : loc("Clean")
    }

    /// The System Junk button: Clean, or Check in dry-run mode.
    public var cleanActionTitle: String { cleanActionTitle(dryRun: isDryRun) }

    /// The Large Files button: Move to Trash, or Check in dry-run mode.
    public var moveFilesActionTitle: String { isDryRun ? loc("Check") : loc("Move to Trash") }

    /// Reads processor load, network throughput, health and the Trash size off the main thread.
    public func refreshMenuBar() async {
        guard dependencies != nil else { return }
        await menuBar.readLoad()
        await performance.refreshHealth()
        await trash.refreshTrashSize()
        await disk.refreshDiskUsage()
    }

    /// The status the agent shows over XPC (REQ-MBA-04, contract `MacGlanzAgent.v1`).
    public func agentStatus(appRunning: Bool = true) -> AgentStatus {
        AgentStatus(
            cpuPercent: menuBar.cpuPercent,
            ramUsedBytes: performance.health?.memory?.used ?? 0,
            freeDiskBytes: performance.health?.disk?.available ?? disk.diskInfo?.available ?? 0,
            batteryPercent: performance.health?.battery?.chargePercent,
            trashBytes: trash.trashSize ?? 0,
            networkBytesPerSecond: menuBar.networkBytesPerSecond,
            appRunning: appRunning
        )
    }
}
