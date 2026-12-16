// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzMCP
import XCTest

/// SPEC-016 §6: the in-memory transport feeds messages in first-in-first-out, returns nil at the
/// end of input, and collects every reply as one line. (The stdio transport reads the real
/// stdin/stdout, so it stays untested by design.)
final class MCPTransportTests: XCTestCase {
    func testMessagesComeOutInOrderThenNilAtEndOfInput() async {
        let transport = InMemoryMCPTransport(messages: ["{\"id\":1}", "{\"id\":2}"])

        let first = await transport.nextMessage()
        let second = await transport.nextMessage()
        let end = await transport.nextMessage()

        XCTAssertEqual(first, Data("{\"id\":1}".utf8))
        XCTAssertEqual(second, Data("{\"id\":2}".utf8))
        XCTAssertNil(end)
    }

    func testAnEmptyTransportIsAtEndOfInputImmediately() async {
        let end = await InMemoryMCPTransport().nextMessage()
        XCTAssertNil(end)
    }

    func testPushAppendsToTheIncomingQueue() async {
        let transport = InMemoryMCPTransport()
        transport.push("{\"id\":1}")
        transport.push("{\"id\":2}")

        let first = await transport.nextMessage()
        transport.push("{\"id\":3}")
        let second = await transport.nextMessage()
        let third = await transport.nextMessage()
        let end = await transport.nextMessage()

        XCTAssertEqual(first, Data("{\"id\":1}".utf8))
        XCTAssertEqual(second, Data("{\"id\":2}".utf8))
        XCTAssertEqual(third, Data("{\"id\":3}".utf8))
        XCTAssertNil(end)
    }

    func testSentMessagesAreCollectedAsJSONObjects() {
        let transport = InMemoryMCPTransport()

        transport.send(Data("{\"jsonrpc\":\"2.0\",\"id\":1,\"result\":{}}".utf8))
        transport.send(Data("{\"jsonrpc\":\"2.0\",\"id\":2,\"result\":{\"ok\":true}}".utf8))

        let sent = transport.sentMessages
        XCTAssertEqual(sent.count, 2)
        XCTAssertEqual(sent[0]["id"]?.intValue, 1)
        XCTAssertEqual(sent[1]["result"]?.objectValue?["ok"]?.boolValue, true)
    }
}
