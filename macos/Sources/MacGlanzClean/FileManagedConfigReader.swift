// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import Synchronization

/// Reads the managed config file (SPEC-020 REQ-MDM-01/04/06): admin-writable, strictly
/// validated, never written by the app. A missing file means nothing is managed (no warning);
/// an unreadable or invalid file means nothing is managed plus a warning — the app runs with the
/// last good (user) config, never with a partial managed one, and never crashes (§6).
public final class FileManagedConfigReader: ManagedConfigReading, @unchecked Sendable {
    private let fileURL: URL
    private let store: any FileExistenceChecking & FileSystemProviding
    private let warning = Mutex<String?>(nil)

    public init(fileURL: URL = ManagedConfig.defaultFileLocation(), store: any FileExistenceChecking & FileSystemProviding) {
        self.fileURL = fileURL
        self.store = store
    }

    public func managedConfig() -> ManagedConfig? {
        guard store.exists(fileURL) else {
            warning.withLock { $0 = nil }
            return nil
        }
        do {
            let config = try ManagedConfig.validate(json: store.data(contentsOf: fileURL))
            warning.withLock { $0 = nil }
            return config
        } catch {
            warning.withLock { $0 = "\(fileURL.path): \(String(describing: error))" }
            return nil
        }
    }

    public var lastWarning: String? {
        warning.withLock { $0 }
    }
}
