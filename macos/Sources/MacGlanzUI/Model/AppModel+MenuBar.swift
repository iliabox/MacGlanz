// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// The menu bar item (SPEC-010, owner decision 4A): part of MacGlanz, off until turned on in
/// Settings. It shows processor, memory, free space, battery, network activity and Trash size,
/// opens MacGlanz and the Trash, and never empties the Trash. Read only.
extension AppModel {
    public func setShowsMenuBarItem(_ shows: Bool) {
        services?.preferences.setShowsMenuBarItem(shows)
        showsMenuBarItem = shows
        logEvent(.settingsChanged, ["setting": "menuBarItem", "value": "\(shows)"])
    }

    /// The separate agent's start-at-login switch (REQ-MBA-05): stored, and activation goes
    /// through the injected port (SMAppService in production). Logged like every setting.
    public func setAgentStartsAtLogin(_ starts: Bool) {
        services?.preferences.setAgentStartsAtLogin(starts)
        agentStartsAtLogin = starts
        do {
            try services?.agentLoginItem?.setRegistered(starts)
        } catch {
            agentLoginItemError = String(describing: error)
        }
        logEvent(.settingsChanged, ["setting": "agentStartsAtLogin", "value": "\(starts)"])
    }

    /// Reads processor load, network throughput, health and the Trash size off the main thread.
    public func refreshMenuBar() async {
        guard let services else { return }
        let load = services.cpuLoad
        cpuPercent = await Task.detached { load.cpuPercent() } .value ?? cpuPercent
        if let network = services.networkActivity {
            networkBytesPerSecond = await Task.detached { network.bytesPerSecond() }.value ?? networkBytesPerSecond
        }
        await refreshHealth()
        refreshTrashSize()
        await refreshDiskUsage()
    }

    /// The status the agent shows over XPC (REQ-MBA-04, contract `MacGlanzAgent.v1`).
    public func agentStatus(appRunning: Bool = true) -> AgentStatus {
        AgentStatus(
            cpuPercent: cpuPercent,
            ramUsedBytes: health?.memory?.used ?? 0,
            freeDiskBytes: health?.disk?.available ?? diskInfo?.available ?? 0,
            batteryPercent: health?.battery?.chargePercent,
            trashBytes: trashSize ?? 0,
            networkBytesPerSecond: networkBytesPerSecond,
            appRunning: appRunning
        )
    }
}
