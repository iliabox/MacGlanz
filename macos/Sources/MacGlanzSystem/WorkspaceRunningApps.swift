// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import MacGlanzCore

/// Running apps from `NSRunningApplication`. Quitting asks the app to quit the normal way, like
/// ⌘Q, so it can ask to save; it never forces (SPEC-007 owner decision 6A).
/// It also asks Launch Services whether any app with a bundle id is on the Mac (REQ-APP-04).
public struct WorkspaceRunningApps: RunningAppControlling, InstalledAppChecking, AppNameResolving {
    public init() {}

    public func isInstalled(bundleID: String) -> Bool {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) != nil
    }

    /// The app's name as Finder shows it, for the permissions audit (SPEC-009).
    public func name(forBundleID bundleID: String) -> String? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID).map {
            FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: "")
        }
    }

    public func isRunning(bundleID: String) -> Bool {
        !bundleID.isEmpty && !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
    }

    public func quit(bundleID: String) {
        guard !bundleID.isEmpty else { return }
        for app in NSRunningApplication.runningApplications(withBundleIdentifier: bundleID) {
            app.terminate()
        }
    }
}
