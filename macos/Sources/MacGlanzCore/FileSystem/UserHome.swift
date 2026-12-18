// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// The person's real home folder. In the sandbox `NSHomeDirectory()` and
/// `homeDirectoryForCurrentUser` name the app's container, so the App Store edition asks the
/// account database instead (SPEC-023 §4, tested with a sandboxed probe).
public enum UserHome {
    public static func current(isMAS: Bool = BuildFlavor.isMAS) -> URL {
        guard isMAS, let entry = getpwuid(getuid()), let path = String(validatingCString: entry.pointee.pw_dir) else {
            return FileManager.default.homeDirectoryForCurrentUser
        }
        return URL(fileURLWithPath: path, isDirectory: true)
    }
}
