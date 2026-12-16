// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// Permissions audit (SPEC-009 REQ-PRV-04, owner decision 3A): read only. Changes are made by
/// the person in System Settings; MacGlanz revokes nothing.
extension AppModel {
    /// Reads the privacy databases off the main thread.
    public func loadPermissions() async {
        guard let services else { return }
        let auditor = services.permissions
        permissionAudit = await Task.detached { auditor.audit() }.value
    }
}
