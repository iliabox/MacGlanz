// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import Synchronization

/// Records audit events in memory instead of a file. Fresh instance per test; mutex-guarded.
public final class RecordingAuditLog: AuditLogging, @unchecked Sendable {
    private let state = Mutex<[AuditEvent]>([])

    public init() {}

    public func append(_ event: AuditEvent) {
        state.withLock { $0.append(event) }
    }

    public var events: [AuditEvent] {
        state.withLock { $0 }
    }
}
