// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
@testable import MacGlanzMCP
import XCTest

/// JSON-RPC 2.0 parsing (REQ-MCP-10): a line that is valid JSON but not an object is a parse
/// error, and a request without an id is a notification.
final class JSONRPCTests: XCTestCase {
    func testAJSONValueThatIsNotAnObjectIsAParseError() {
        XCTAssertThrowsError(try JSONRPC.parse(Data("[1]".utf8))) { error in
            XCTAssertEqual((error as NSError).code, JSONRPC.parseError)
        }
    }

    func testARequestWithoutAnIDIsANotification() throws {
        let request = try JSONRPC.parse(Data("{\"method\":\"ping\"}".utf8))
        XCTAssertNil(request.id)
        XCTAssertEqual(request.method, "ping")
    }

    func testStringAndIntIDsAreBothAccepted() throws {
        XCTAssertEqual(try JSONRPC.parse(Data("{\"id\":\"a\",\"method\":\"m\"}".utf8)).id, .string("a"))
        XCTAssertEqual(try JSONRPC.parse(Data("{\"id\":7,\"method\":\"m\"}".utf8)).id, .int(7))
    }
}
