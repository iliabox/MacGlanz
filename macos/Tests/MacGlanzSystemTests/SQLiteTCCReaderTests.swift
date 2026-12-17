// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import MacGlanzSystem
import SQLite3
import XCTest

/// SPEC-009 REQ-PRV-04: the reader on throwaway databases shaped like TCC.db. A database it cannot
/// read is nil ("Full Disk Access is needed"), never an empty list ("no app has access").
final class SQLiteTCCReaderTests: XCTestCase {
    private var folder = URL(filePath: "/")

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "MacGlanzTCC-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: folder)
    }

    private func database(_ sql: String) throws -> URL {
        let url = folder.appending(path: "TCC.db")
        var handle: OpaquePointer?
        defer { sqlite3_close(handle) }
        guard sqlite3_open(url.path, &handle) == SQLITE_OK, sqlite3_exec(handle, sql, nil, nil, nil) == SQLITE_OK else {
            throw CocoaError(.fileWriteUnknown)
        }
        return url
    }

    func testReadsEveryColumnAndSkipsARowWithoutAClient() throws {
        let url = try database("""
            CREATE TABLE access (service TEXT, client TEXT, client_type INTEGER, auth_value INTEGER, extra TEXT);
            INSERT INTO access VALUES ('kTCCServiceCamera', 'com.example.Atlas', 0, 2, 'x');
            INSERT INTO access VALUES ('kTCCServiceMicrophone', NULL, 0, 2, 'x');
            INSERT INTO access VALUES ('kTCCServiceMicrophone', '/usr/local/bin/recorder', 1, 0, 'x');
            """)

        XCTAssertEqual(SQLiteTCCReader().accessRows(in: url), [
            TCCAccessRow(service: "kTCCServiceCamera", client: "com.example.Atlas", clientIsPath: false, authValue: 2),
            TCCAccessRow(service: "kTCCServiceMicrophone", client: "/usr/local/bin/recorder", clientIsPath: true, authValue: 0)
        ])
    }

    func testAnEmptyTableIsAnEmptyListNotAFailure() throws {
        let url = try database("CREATE TABLE access (service TEXT, client TEXT, client_type INTEGER, auth_value INTEGER);")
        XCTAssertEqual(SQLiteTCCReader().accessRows(in: url), [])
    }

    func testAMissingDatabaseIsNilAndIsNotCreated() {
        let url = folder.appending(path: "missing.db")
        XCTAssertNil(SQLiteTCCReader().accessRows(in: url))
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path), "read only: nothing is ever written")
    }

    func testADamagedOrUnknownDatabaseIsNil() throws {
        let damaged = folder.appending(path: "damaged.db")
        try Data(repeating: 0x41, count: 4_096).write(to: damaged)
        XCTAssertNil(SQLiteTCCReader().accessRows(in: damaged))
        XCTAssertNil(SQLiteTCCReader().accessRows(in: try database("CREATE TABLE other (id INTEGER);")))
    }
}
