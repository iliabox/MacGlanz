// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// English texts that come from data and not from the code, in the app's language (REQ-UI-12).
enum SystemTexts {
    /// A bundled rule's summary. A plugin's own summary is shown as its author wrote it.
    static func ruleSummary(_ summary: String) -> String {
        translatedRuleSummary(summary) ?? summary
    }

    static func translatedRuleSummary(_ summary: String) -> String? {
        systemRuleSummary(summary) ?? developerRuleSummary(summary) ?? packageRuleSummary(summary)
    }

    private static func developerRuleSummary(_ summary: String) -> String? {
        switch summary {
        case "Xcode build cache (DerivedData)": loc("Xcode build cache (DerivedData)")
        case "Old Xcode archive files": loc("Old Xcode archive files")
        case "iOS device support files": loc("iOS device support files")
        case "watchOS device support files": loc("watchOS device support files")
        case "tvOS device support files": loc("tvOS device support files")
        default: nil
        }
    }

    private static func packageRuleSummary(_ summary: String) -> String? {
        switch summary {
        case "npm download cache": loc("npm download cache")
        case "Yarn download cache": loc("Yarn download cache")
        case "pip download cache": loc("pip download cache")
        case "uv cache of Python packages": loc("uv cache of Python packages")
        case "Homebrew download cache": loc("Homebrew download cache")
        case "CocoaPods cache": loc("CocoaPods cache")
        case "Swift Package Manager cache": loc("Swift Package Manager cache")
        case "Go build cache": loc("Go build cache")
        case "Go module download cache": loc("Go module download cache")
        case "Gradle cache": loc("Gradle cache")
        default: nil
        }
    }

    private static func systemRuleSummary(_ summary: String) -> String? {
        switch summary {
        case "Safari cache": loc("Safari cache")
        case "Chrome cache": loc("Chrome cache")
        case "Firefox cache": loc("Firefox cache")
        case "Crash and diagnostic reports": loc("Crash and diagnostic reports")
        case "User application logs": loc("User application logs")
        case "Temporary files in /private/tmp": loc("Temporary files in \("/private/tmp")")
        case "Temporary files in /private/var/tmp": loc("Temporary files in \("/private/var/tmp")")
        case "Temporary files in /private/var/folders": loc("Temporary files in \("/private/var/folders")")
        default: nil
        }
    }

    /// The disk's own SMART verdict; an unknown one is shown as the disk says it.
    static func smartVerdict(_ verdict: String) -> String {
        switch verdict {
        case "Verified": loc("Verified")
        case "Failing": loc("Failing")
        default: verdict
        }
    }
}
