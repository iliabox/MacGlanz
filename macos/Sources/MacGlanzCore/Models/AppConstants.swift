// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Constants shared by every module.
public enum AppConstants {
    /// The app's bundle id, used for the Application Support subfolder (history, audit log,
    /// rule plugins) and the agent's XPC service name.
    public static let bundleID = "dev.aistra.macglanz"
    /// The menu bar agent's bundle id (`project.yml`); only it and the app may talk over XPC.
    public static let agentBundleID = "dev.aistra.macglanz.agent"
    /// The signing identifier of `macglanz-mcp`, which asks the app for the person's answers.
    public static let mcpBundleID = "dev.aistra.macglanz.mcp"
    /// The version of this code, for the bare binaries: they have no Info.plist. The release stops when
    /// its tag differs, and a test keeps `MARKETING_VERSION` in project.yml equal.
    public static let version = "1.1.1"
}
