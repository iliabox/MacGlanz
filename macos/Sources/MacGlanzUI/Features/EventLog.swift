// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import MacGlanzCore

/// The audit log as a screen writes to it (SPEC-014), for what the Cleaner does not see.
struct EventLog: Sendable {
    let audit: (any AuditLogStore)?
    let clock: any Clock

    func record(_ type: AuditEventType, actor: AuditActor = .user, _ details: [String: String] = [:]) {
        audit?.append(AuditEvent(time: clock.now(), type: type, actor: actor, details: details))
    }
}
