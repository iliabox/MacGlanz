// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// Heavy processes (SPEC-008 REQ-PRF-04/05, owner decisions 2A and 3A): the heaviest by
/// processor and by memory; a confirmed normal Quit only for the person's regular apps; no force
/// quit and no "free RAM" action.
extension AppModel {
    /// How many of each list the screen shows.
    static let topProcessCount = 10

    /// Takes another look off the main thread; processor shares are since the last look.
    public func refreshProcesses() async {
        guard let services else { return }
        let listing = services.processes
        runningProcesses = await Task.detached { listing.snapshot() }.value
    }

    public var topProcessesByCPU: [RunningProcess] {
        Array(runningProcesses.sorted { ($0.cpuPercent, $0.memory) > ($1.cpuPercent, $1.memory) }.prefix(Self.topProcessCount))
    }

    public var topProcessesByMemory: [RunningProcess] {
        Array(runningProcesses.sorted { ($0.memory, $0.cpuPercent) > ($1.memory, $1.cpuPercent) }.prefix(Self.topProcessCount))
    }

    public func requestQuitProcess(_ process: RunningProcess) {
        guard services != nil, process.canQuit else { return }
        pendingConfirmation = PendingConfirmation(
            kind: .quitProcess(pid: process.pid),
            title: loc("Quit “\(process.name)”?"),
            message: loc("The app quits the normal way and may ask you to save your work first."),
            confirmTitle: loc("Quit"),
            isDestructive: false
        )
    }

    /// Only an app that the last look listed as a regular app is asked to quit.
    public func quitProcess(pid: Int32) {
        guard let services, runningProcesses.contains(where: { $0.pid == pid && $0.canQuit }) else { return }
        services.appQuitter.quit(processID: pid)
        let name = runningProcesses.first { $0.pid == pid }?.name ?? "\(pid)"
        logEvent(.appQuit, ["name": name, "pid": "\(pid)"])
    }
}
