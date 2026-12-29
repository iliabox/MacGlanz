// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Synchronization

/// The path being read now, for the screens to show while something long runs. Only the last one is
/// kept and nothing is sent anywhere: a screen looks a few times a second, so a scan of hundreds of
/// thousands of folders costs no more than a scan without it.
public final class WorkFeed: Sendable {
    private let path = Mutex<String?>(nil)

    public init() {}

    public var current: String? { path.withLock { $0 } }

    public func note(_ url: URL) {
        let text = url.path(percentEncoded: false)
        path.withLock { $0 = text }
    }
}
