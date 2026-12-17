// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Constants shared by every module.
public enum AppConstants {
    /// The app's bundle id, used for the Application Support subfolder (history, audit log,
    /// rule plugins) and the agent's XPC service name.
    public static let bundleID = "dev.aistra.macglanz"
    /// The version of this code, for the bare binaries: they have no Info.plist. The release stops when
    /// its tag differs, and a test keeps `MARKETING_VERSION` in project.yml equal.
    public static let version = "1.1.0"
}
