// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// Online-only detection via the file's ubiquitous-item resource values
/// (`NSURLIsUbiquitousItemKey` and the downloaded flag, SPEC-018 REQ-CLD-03). Read-only.
public struct URLResourceFileFlags: CloudFileFlagReading {
    public init() {}

    public func isOnlineOnly(_ url: URL) -> Bool {
        let values = try? url.resourceValues(forKeys: [.isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey])
        guard values?.isUbiquitousItem == true else { return false }
        return values?.ubiquitousItemDownloadingStatus == .notDownloaded
    }
}
