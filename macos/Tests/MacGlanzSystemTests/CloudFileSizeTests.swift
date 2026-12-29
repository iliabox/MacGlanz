// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import MacGlanzSystem
import XCTest

/// SPEC-018 REQ-CLD-01/03: a file that is not downloaded takes nothing on disk, so its length is
/// read apart from its place on disk, and it is recognised by the system's dataless flag.
final class CloudFileSizeTests: XCTestCase {
    func testAFileWithNothingOnDiskKeepsItsLength() throws {
        let url = FileManager.default.temporaryDirectory.appending(component: UUID().uuidString)
        try Data().write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let handle = try FileHandle(forWritingTo: url)
        try handle.truncate(atOffset: 1_000_000)
        try handle.close()

        let attributes = try FileManagerFileSystem().attributes(of: url)

        XCTAssertEqual(attributes.logicalSize, 1_000_000)
        XCTAssertLessThan(attributes.size, 1_000_000)
    }

    /// Only the kernel sets the flag, so the test hands it in.
    func testADatalessFileOfAnyProviderIsOnlineOnly() {
        let file = URL(filePath: "/Users/test/Library/CloudStorage/Dropbox/a.pdf")

        XCTAssertTrue(URLResourceFileFlags { _ in UInt32(SF_DATALESS) }.isOnlineOnly(file))
        XCTAssertFalse(URLResourceFileFlags { _ in 0 }.isOnlineOnly(file))
    }
}
