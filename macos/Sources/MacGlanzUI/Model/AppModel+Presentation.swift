// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import MacGlanzCore

extension AppModel {
    /// Health, the Trash size and the disk, read along with the menu bar's load.
    func refreshMenuBarReadings() async {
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
