// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// What runs on this Mac: apps from the workspace, tools such as `xcodebuild` from the process list.
public struct SystemActivity: ActivityChecking {
    private let apps: any RunningAppControlling
    private let processes: any ProcessSampling

    public init(apps: any RunningAppControlling = WorkspaceRunningApps(), processes: any ProcessSampling = ProcSampler()) {
        self.apps = apps
        self.processes = processes
    }

    public func isAppRunning(bundleID: String) -> Bool? {
        apps.isRunning(bundleID: bundleID)
    }

    public func isProcessRunning(name: String) -> Bool? {
        let running = processes.sample()
        // There is always this process: an empty list means the list could not be read.
        return running.isEmpty ? nil : running.contains { $0.name == name }
    }
}
