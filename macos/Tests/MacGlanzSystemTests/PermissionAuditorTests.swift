// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import MacGlanzSystem
import Synchronization
import XCTest

/// SPEC-009 REQ-PRV-04 with owner decision 3A: which apps hold camera, microphone, contacts and
/// Full Disk Access, read only from the privacy databases through a mock TCC reader; the real
/// TCC.db is never opened.
final class PermissionAuditorTests: XCTestCase {
    private struct Names: AppNameResolving {
        func name(forBundleID bundleID: String) -> String? {
            ["com.example.Atlas": "Atlas", "com.example.Lumen": "Lumen"][bundleID]
        }
    }

    /// A mock database: programmed rows per path, nil for an unreadable one.
    private final class MockTCCReader: TCCDatabaseReading {
        private let state = Mutex<(databases: [String: [TCCAccessRow]?], opened: [URL])>(([:], []))

        var databases: [String: [TCCAccessRow]?] {
            get { state.withLock { $0.databases } }
            set { state.withLock { $0.databases = newValue } }
        }

        var opened: [URL] { state.withLock { $0.opened } }

        func accessRows(in database: URL) -> [TCCAccessRow]? {
            state.withLock { state in
                state.opened.append(database)
                return state.databases[database.path(percentEncoded: false)] ?? nil
            }
        }
    }

    private func row(_ service: String, _ client: String, type: Int32 = 0, auth: Int32 = 2) -> TCCAccessRow {
        TCCAccessRow(service: service, client: client, clientIsPath: type == 1, authValue: auth)
    }

    private let userDB = URL(filePath: "/db/user.db")
    private let systemDB = URL(filePath: "/db/system.db")

    private func auditor(_ reader: MockTCCReader) -> PermissionAuditor {
        PermissionAuditor(reader: reader, userDatabase: userDB, systemDatabase: systemDB, names: Names())
    }

    func testGrantedPermissionsPerAppFromBothDatabases() {
        let reader = MockTCCReader()
        reader.databases = [
            "/db/user.db": [
                row("kTCCServiceCamera", "com.example.Atlas"),
                row("kTCCServiceMicrophone", "com.example.Atlas"),
                row("kTCCServiceAddressBook", "com.example.Lumen", auth: 0),
                row("kTCCServiceMicrophone", "/usr/local/bin/recorder", type: 1),
                row("kTCCServiceAppleEvents", "com.example.Lumen")
            ],
            "/db/system.db": [row("kTCCServiceSystemPolicyAllFiles", "com.example.Lumen")]
        ]

        let audit = auditor(reader).audit()

        XCTAssertTrue(audit.isComplete)
        XCTAssertEqual(audit.grants, [
            PermissionGrant(client: "com.example.Atlas", name: "Atlas", permissions: [.camera, .microphone]),
            PermissionGrant(client: "com.example.Lumen", name: "Lumen", permissions: [.fullDiskAccess]),
            PermissionGrant(client: "/usr/local/bin/recorder", name: "recorder", permissions: [.microphone])
        ])
        XCTAssertEqual(reader.opened, [userDB, systemDB])
    }

    func testAnUnreadableDatabaseSaysFullDiskAccessIsNeeded() {
        let reader = MockTCCReader()
        reader.databases = ["/db/user.db": nil, "/db/system.db": nil]

        let audit = auditor(reader).audit()

        XCTAssertNil(audit.grants)
        XCTAssertFalse(audit.isComplete)
    }

    func testAnUnreadableSystemDatabaseIsIncompleteButStillShowsTheUser() {
        let reader = MockTCCReader()
        reader.databases = [
            "/db/user.db": [row("kTCCServiceCamera", "com.example.Atlas")],
            "/db/system.db": nil
        ]

        let audit = auditor(reader).audit()

        XCTAssertFalse(audit.isComplete)
        XCTAssertEqual(audit.grants, [PermissionGrant(client: "com.example.Atlas", name: "Atlas", permissions: [.camera])])
    }
}
