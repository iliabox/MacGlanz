// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Which flavor of the app this binary is. The Mac App Store build carries a reduced feature set,
/// labeled in the UI. scripts/package-app.sh --mas compiles it with `-DMAS`; Xcode cannot pass a
/// flag to a package, so the project (project.yml) names the edition in the app's Info.plist.
public enum BuildFlavor {
    public static let editionKey = "MacGlanzEdition"

    public static var isMAS: Bool {
        #if MAS
        return true
        #else
        return isMAS(infoDictionary: Bundle.main.infoDictionary)
        #endif
    }

    static func isMAS(infoDictionary: [String: Any]?) -> Bool {
        infoDictionary?[editionKey] as? String == "app-store"
    }

    /// The edition line shown in About / Settings, e.g. "Mac App Store edition".
    public static var editionLine: String? {
        isMAS ? "Mac App Store edition — reduced feature set" : nil
    }
}
