// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// Activity (SPEC-014 REQ-AUD-04, owner decisions 6A, 7A, 9A): the audit log newest first, with a
/// type filter and search, a check of the hash chain and a JSON export. The model also logs what
/// the Cleaner does not see: scans, settings, shredding and app quits. The log stays on the Mac.
extension AppModel {
    var events: EventLog {
        EventLog(audit: services?.audit, clock: services?.clock ?? SystemClock())
    }

    func logEvent(_ type: AuditEventType, actor: AuditActor = .user, _ details: [String: String] = [:]) {
        events.record(type, actor: actor, details)
    }
}
