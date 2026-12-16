// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import SQLite3

/// Permissions audit (SPEC-009 REQ-PRV-04, owner decision 3A): which apps and tools hold camera,
/// microphone, contacts and Full Disk Access, read from macOS's privacy databases (TCC) through the
/// `TCCDatabaseReading` port. The databases are opened read only and nothing is ever changed or
/// revoked. macOS shows them only with Full Disk Access; without it the audit says so and the
/// screen links to System Settings.
public struct PermissionAuditor: PermissionAuditing {
    private static let services: [String: PrivacyPermission] = [
        "kTCCServiceCamera": .camera,
        "kTCCServiceMicrophone": .microphone,
        "kTCCServiceAddressBook": .contacts,
        "kTCCServiceSystemPolicyAllFiles": .fullDiskAccess
    ]
    /// `auth_value`: 2 allowed, 3 limited.
    private static let granted: Set<Int32> = [2, 3]

    private let reader: any TCCDatabaseReading
    private let userDatabase: URL
    private let systemDatabase: URL
    private let names: any AppNameResolving

    public init(reader: any TCCDatabaseReading, userDatabase: URL, systemDatabase: URL, names: any AppNameResolving) {
        self.reader = reader
        self.userDatabase = userDatabase
        self.systemDatabase = systemDatabase
        self.names = names
    }

    private struct Row: Hashable {
        let client: String
        let isPath: Bool
        let permission: PrivacyPermission
    }

    public func audit() -> PermissionAudit {
        guard let user = reader.accessRows(in: userDatabase) else { return PermissionAudit(grants: nil, isComplete: false) }
        let system = reader.accessRows(in: systemDatabase)
        let all = (user + (system ?? [])).compactMap { row -> Row? in
            guard let permission = Self.services[row.service], Self.granted.contains(row.authValue) else { return nil }
            return Row(client: row.client, isPath: row.clientIsPath, permission: permission)
        }
        let byClient = Dictionary(grouping: Set(all), by: { $0.client })
        let grants = byClient.map { client, rows in
            let held = Set(rows.map(\.permission))
            let isPath = rows.contains(where: \.isPath)
            let name = isPath ? URL(filePath: client).lastPathComponent : names.name(forBundleID: client) ?? client
            return PermissionGrant(client: client, name: name, permissions: PrivacyPermission.allCases.filter(held.contains))
        }
        return PermissionAudit(
            grants: grants.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending },
            isComplete: system != nil
        )
    }
}

extension PermissionAuditor {
    /// The user's and the Mac's databases.
    public static func standard(names: any AppNameResolving) -> Self {
        let tail = "Library/Application Support/com.apple.TCC/TCC.db"
        return Self(
            reader: SQLiteTCCReader(),
            userDatabase: FileManager.default.homeDirectoryForCurrentUser.appending(path: tail),
            systemDatabase: URL(filePath: "/" + tail), names: names
        )
    }
}

/// The real TCC reader: opens the database read-only through SQLite. Infrastructure adapter.
public struct SQLiteTCCReader: TCCDatabaseReading {
    public init() {}

    public func accessRows(in database: URL) -> [TCCAccessRow]? {
        var handle: OpaquePointer?
        defer { sqlite3_close(handle) }
        guard sqlite3_open_v2(database.path, &handle, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { return nil }
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        let sql = "SELECT service, client, client_type, auth_value FROM access"
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK else { return nil }
        var rows: [TCCAccessRow] = []
        while true {
            let step = sqlite3_step(statement)
            if step == SQLITE_DONE { return rows }
            guard step == SQLITE_ROW else { return nil }
            guard let service = text(statement, 0), let client = text(statement, 1) else { continue }
            rows.append(TCCAccessRow(
                service: service, client: client,
                clientIsPath: sqlite3_column_int(statement, 2) == 1,
                authValue: sqlite3_column_int(statement, 3)
            ))
        }
    }

    private func text(_ statement: OpaquePointer?, _ column: Int32) -> String? {
        sqlite3_column_text(statement, column).map { String(cString: $0) }
    }
}
