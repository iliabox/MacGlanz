// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// Online-only detection (SPEC-018 REQ-CLD-03), read-only: the system's dataless flag, which the
/// files of any provider carry when their content is not on this disk, or iCloud's "not downloaded".
public struct URLResourceFileFlags: CloudFileFlagReading {
    private let statFlags: @Sendable (URL) -> UInt32

    /// `statFlags` reads `stat.st_flags`; tests hand it in, only the kernel can set the dataless flag.
    public init(statFlags: (@Sendable (URL) -> UInt32)? = nil) {
        self.statFlags = statFlags ?? Self.flags
    }

    public func isOnlineOnly(_ url: URL) -> Bool {
        if statFlags(url) & UInt32(SF_DATALESS) != 0 { return true }
        let values = try? url.resourceValues(forKeys: [.isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey])
        guard values?.isUbiquitousItem == true else { return false }
        return values?.ubiquitousItemDownloadingStatus == .notDownloaded
    }

    private static func flags(of url: URL) -> UInt32 {
        var info = stat()
        return lstat(url.path(percentEncoded: false), &info) == 0 ? info.st_flags : 0
    }
}
