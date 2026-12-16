// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzClean
import MacGlanzCore
import TestingUtilities
import XCTest

/// SPEC-020 REQ-MDM-04/06: the managed-config file is read strictly — missing means nothing
/// managed, invalid or unreadable means nothing managed plus a warning, and the app never writes it.
final class FileManagedConfigReaderTests: XCTestCase {
    private let fileURL = URL(filePath: "/Library/Application Support/dev.aistra.macglanz/managed-config.json")

    func testMissingFileMeansNothingManagedWithoutWarning() {
        let reader = FileManagedConfigReader(fileURL: fileURL, store: MockFileStore())
        XCTAssertNil(reader.managedConfig())
        XCTAssertNil(reader.lastWarning)
    }

    func testValidFileIsReturned() throws {
        let store = MockFileStore()
        store.addFileData(fileURL.path, Data(#"{ "managed": true, "dryRun": true }"#.utf8))
        let reader = FileManagedConfigReader(fileURL: fileURL, store: store)
        XCTAssertEqual(reader.managedConfig(), ManagedConfig(managed: true, dryRun: true))
        XCTAssertNil(reader.lastWarning)
    }

    func testInvalidFileIsRejectedWholesaleWithAWarning() {
        let store = MockFileStore()
        store.addFileData(fileURL.path, Data(#"{ "dryRun": true, "typo": 1 }"#.utf8))
        let reader = FileManagedConfigReader(fileURL: fileURL, store: store)
        // One invalid key rejects the whole file: no partial application (REQ-MDM-04).
        XCTAssertNil(reader.managedConfig())
        XCTAssertEqual(reader.lastWarning.map { $0.contains("unknownKey") || $0.contains("typo") }, true)
    }

    func testUnreadableFileMeansNothingManagedPlusWarning() {
        let store = MockFileStore()
        store.addFile(fileURL.path, size: 10) // a size-only file cannot be read as data
        let reader = FileManagedConfigReader(fileURL: fileURL, store: store)
        XCTAssertNil(reader.managedConfig())
        XCTAssertNotNil(reader.lastWarning)
    }

    func testTheReaderNeverWritesTheFile() {
        let store = MockFileStore()
        store.addFileData(fileURL.path, Data(#"{ "dryRun": true }"#.utf8))
        let reader = FileManagedConfigReader(fileURL: fileURL, store: store)
        _ = reader.managedConfig()
        XCTAssertTrue(store.written.isEmpty)
        XCTAssertTrue(store.appended.isEmpty)
        XCTAssertTrue(store.removed.isEmpty)
    }
}
