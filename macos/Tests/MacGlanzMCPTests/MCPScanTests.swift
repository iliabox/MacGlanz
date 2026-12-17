// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import MacGlanzMCP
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

    private let byRoot: [String?: [ScanItem]] = [
        nil: [MCPTestHarness.item("/Users/test/home")],
        "/Users/test/Work": [MCPTestHarness.item("/Users/test/Work/a"), MCPTestHarness.item("/private/tmp/shared")],
        "/Volumes/Disk": [MCPTestHarness.item("/Volumes/Disk/b"), MCPTestHarness.item("/private/tmp/shared")]
    ]

    private func paths(_ harness: MCPTestHarness, _ tool: String, _ arguments: [String: JSONValue]) async -> Set<String> {
        let answer = harness.toolJSON(await harness.callTool(tool, arguments))
        let paths = answer?["items"]?.arrayValue?.compactMap { $0["path"]?.stringValue } ?? []
        XCTAssertEqual(paths.count, Set(paths).count, "an item two roots share is listed once")
        return Set(paths.map { $0.replacingOccurrences(of: "file://", with: "") })
    }

    /// Only the first root used to be scanned, without a word about the others.
    func testEveryRootIsScanned() async {
        let harness = MCPTestHarness(items: [], byRoot: byRoot)
        let arguments: [String: JSONValue] = ["modules": ["rooted"], "roots": ["~/Work", "/Volumes/Disk/", "/Volumes/Disk"]]

        for tool in ["scan", "plan_clean"] {
            let found = await paths(harness, tool, arguments)
            XCTAssertEqual(found, ["/Users/test/Work/a", "/Volumes/Disk/b", "/private/tmp/shared"], tool)
        }
        let withoutRoots = await paths(harness, "scan", ["modules": ["rooted"]])
        XCTAssertEqual(withoutRoots, ["/Users/test/home"])
    }

    /// A huge number from an agent used to crash the server.
    func testANumberThatDoesNotFitIsAnError() async {
        let harness = MCPTestHarness(items: [], byRoot: byRoot)
        let reply = await harness.callTool("scan", ["modules": ["rooted"], "minSize": .double(1e30)])
        XCTAssertEqual(reply["error"]?.objectValue?["code"]?.intValue, Int64(JSONRPC.invalidParams))
    }

    func testARootThatIsNotAFullPathIsAnError() async {
        let harness = MCPTestHarness(items: [], byRoot: byRoot)
        for root in ["Work", "", "~other/Work", "/Users/test/../admin"] {
            let reply = await harness.callTool("scan", ["modules": ["rooted"], "roots": [.string(root)]])
            XCTAssertEqual(reply["error"]?.objectValue?["code"]?.intValue, Int64(JSONRPC.invalidParams), root)
        }
    }
}
