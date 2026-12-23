// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import TestingUtilities
import XCTest
@testable import MacGlanzUI

/// SPEC-009 REQ-PRV-04 through the UI model (owner decision 3A): the audit is only read.
@MainActor
final class PermissionsTests: XCTestCase {
    func testTheAuditIsReadWhenAsked() async throws {
        let grant = PermissionGrant(client: "com.example.Atlas", name: "Atlas", permissions: [.camera])
        let audit = PermissionAudit(grants: [grant], isComplete: true)
        let model = try JunkFixture(permissions: StubPermissions(audit)).makeModel()
        XCTAssertNil(model.privacy.permissionAudit)

        await model.privacy.loadPermissions()

        XCTAssertEqual(model.privacy.permissionAudit, audit)
    }
}
