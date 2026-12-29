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
        switch summary {
        case "Safari cache": loc("Safari cache")
        case "Chrome cache": loc("Chrome cache")
        case "Firefox cache": loc("Firefox cache")
        case "Crash and diagnostic reports": loc("Crash and diagnostic reports")
        case "User application logs": loc("User application logs")
        case "Temporary files in /private/tmp": loc("Temporary files in \("/private/tmp")")
        case "Temporary files in /private/var/tmp": loc("Temporary files in \("/private/var/tmp")")
        case "Temporary files in /private/var/folders": loc("Temporary files in \("/private/var/folders")")
        case "Xcode build cache (DerivedData)": loc("Xcode build cache (DerivedData)")
        case "Old Xcode archive files": loc("Old Xcode archive files")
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
