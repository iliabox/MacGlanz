// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Which flavor of the app this binary is. The Mac App Store build is sandboxed, has fewer screens and
/// its own name. scripts/package-app.sh --mas compiles it with `-DMAS`; Xcode cannot pass a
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

    /// What this edition calls itself on screen.
    public static var appName: String { appName(isMAS: isMAS) }

    public static func appName(isMAS: Bool) -> String {
        isMAS ? "Glanz for Mac" : "MacGlanz"
    }

    static func isMAS(infoDictionary: [String: Any]?) -> Bool {
        infoDictionary?[editionKey] as? String == "app-store"
    }
}
