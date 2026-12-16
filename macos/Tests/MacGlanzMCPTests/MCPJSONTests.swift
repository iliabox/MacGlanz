// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
@testable import MacGlanzMCP
import XCTest

/// The JSON the MCP tools return: ISO 8601 dates, sorted keys, slashes not escaped.
final class MCPJSONTests: XCTestCase {
    private struct Payload: Encodable {
        let zebra: String
        let alpha: Int
        let when: Date
    }

    func testEncodeSortsKeysUsesISO8601DatesAndKeepsSlashes() throws {
        let payload = Payload(zebra: "/Users/test/a", alpha: 1, when: Date(timeIntervalSince1970: 1_800_000_000))

        let json = try MCPJSON.encode(payload)

        XCTAssertEqual(json, "{\"alpha\":1,\"when\":\"2027-01-15T08:00:00Z\",\"zebra\":\"/Users/test/a\"}")
    }

    func testEncodeMatchesWhatTheToolsSend() throws {
        let report = ScanReport(
            module: "stub", items: [], startedAt: Date(timeIntervalSince1970: 1_000),
            finishedAt: Date(timeIntervalSince1970: 1_010)
        )

        let json = try MCPJSON.encode(report)
        let object = try XCTUnwrap(try JSONDecoder().decode(JSONValue.self, from: Data(json.utf8)).objectValue)

        XCTAssertEqual(object["module"]?.stringValue, "stub")
        XCTAssertEqual(object["startedAt"]?.stringValue, "1970-01-01T00:16:40Z")
    }
}
