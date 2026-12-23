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
        guard !isSettingManaged(.agentStartsAtLogin) else { return }
        let applied = registerAgent(starts)
        services?.preferences.setAgentStartsAtLogin(applied)
        agentStartsAtLogin = applied
        logEvent(.settingsChanged, ["setting": "agentStartsAtLogin", "value": "\(applied)"])
    }

    /// False when this build has no agent inside (`swift run`, the Mac App Store edition).
    public var canStartAgentAtLogin: Bool { services?.agentLoginItem != nil }

    /// A managed config decides in place of the person (SPEC-020); without one nothing happens here.
    public func applyManagedAgentSetting() {
        guard isSettingManaged(.agentStartsAtLogin), let item = services?.agentLoginItem,
              item.isRegistered != agentStartsAtLogin
        else { return }
        _ = registerAgent(agentStartsAtLogin)
    }

    /// Returns what really applies now, so the switch never shows a registration that failed.
    private func registerAgent(_ starts: Bool) -> Bool {
        agentLoginItemError = nil
        guard let item = services?.agentLoginItem else { return starts }
        do {
            try item.setRegistered(starts)
            return starts
        } catch AgentLoginItemError.needsApproval {
            agentLoginItemError = loc("Allow MacGlanz in System Settings → General → Login Items.")
            return starts
        } catch {
            agentLoginItemError = error.localizedDescription
            return item.isRegistered
        }
    }

    /// Reads processor load, network throughput, health and the Trash size off the main thread.
    public func refreshMenuBar() async {
        guard let services else { return }
        let load = services.cpuLoad
        cpuPercent = await Task.detached { load.cpuPercent() } .value ?? cpuPercent
        if let network = services.networkActivity {
            networkBytesPerSecond = await Task.detached { network.bytesPerSecond() }.value ?? networkBytesPerSecond
        }
        await performance.refreshHealth()
        await refreshTrashSize()
        await refreshDiskUsage()
    }

    /// The status the agent shows over XPC (REQ-MBA-04, contract `MacGlanzAgent.v1`).
    public func agentStatus(appRunning: Bool = true) -> AgentStatus {
        AgentStatus(
            cpuPercent: cpuPercent,
            ramUsedBytes: performance.health?.memory?.used ?? 0,
            freeDiskBytes: performance.health?.disk?.available ?? diskInfo?.available ?? 0,
            batteryPercent: performance.health?.battery?.chargePercent,
            trashBytes: trashSize ?? 0,
            networkBytesPerSecond: networkBytesPerSecond,
            appRunning: appRunning
        )
    }
}
