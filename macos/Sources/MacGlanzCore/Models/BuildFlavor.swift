// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Which flavor of the app this binary is. The Mac App Store build is compiled with `-DMAS`
/// (see scripts/package-app.sh --mas) and carries a reduced feature set, labeled in the UI.
public enum BuildFlavor {
    public static var isMAS: Bool {
        #if MAS
        return true
        #else
        return false
        #endif
    }

    /// The edition line shown in About / Settings, e.g. "Mac App Store edition".
    public static var editionLine: String? {
        isMAS ? "Mac App Store edition — reduced feature set" : nil
    }
}
