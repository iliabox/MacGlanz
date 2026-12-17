// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import MacGlanzCore
import XCTest

/// REQ-MCP-03/12: the read-only `scan` tool always answers, with the full totals and the largest items.
final class MCPScanTests: XCTestCase {
    private let items = [
        MCPTestHarness.item("/Users/test/Library/Caches/test/small", size: 10),
        MCPTestHarness.item("/Users/test/Library/Caches/test/large", size: 3_000),
        MCPTestHarness.item("/Users/test/Library/Caches/test/middle", size: 200)
    ]

    func testAScanWithTooManyItemsListsTheLargestAndCountsAll() async throws {
        let harness = MCPTestHarness(items: items, maxItemsPerScan: 2)

        let reply = await harness.callTool("scan", ["modules": ["stub"]])
        let answer = try XCTUnwrap(harness.toolJSON(reply))

        XCTAssertEqual(answer["items"]?.arrayValue?.compactMap { $0["size"]?.intValue }, [3_000, 200])
        XCTAssertEqual(answer["itemCount"]?.intValue, 3)
        XCTAssertEqual(answer["totalBytes"]?.intValue, 3_210)
        let category = try XCTUnwrap(answer["categories"]?.arrayValue?.first)
        XCTAssertEqual(category["category"]?.stringValue, ScanCategory.systemJunk.rawValue)
        XCTAssertEqual(category["itemCount"]?.intValue, 3)
        XCTAssertEqual(category["totalBytes"]?.intValue, 3_210)
        XCTAssertTrue(answer["warnings"]?.arrayValue?.first?.stringValue?.contains("2 largest of 3") == true)
    }

    func testAScanThatFitsListsEverythingWithoutAWarning() async throws {
        let harness = MCPTestHarness(items: items, maxItemsPerScan: 3)

        let reply = await harness.callTool("scan", ["modules": ["stub"]])
        let answer = try XCTUnwrap(harness.toolJSON(reply))

        XCTAssertEqual(answer["items"]?.arrayValue?.count, 3)
        XCTAssertEqual(answer["warnings"]?.arrayValue, [])
    }
}
