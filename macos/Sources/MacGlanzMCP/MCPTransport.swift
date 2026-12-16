// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import Synchronization

/// The byte channel of the MCP server (SPEC-016 §6): newline-delimited JSON-RPC 2.0 messages.
/// Production reads stdin and writes stdout; tests use the in-memory fake.
public protocol MCPTransport: Sendable {
    /// The next message, or nil at end of input.
    func nextMessage() async throws -> Data?
    /// Sends one message (one line).
    func send(_ message: Data) throws
}

/// stdio transport (REQ-MCP-01): one JSON-RPC message per line on stdin/stdout.
/// No network listener, no credentials (REQ-MCP-02).
public struct StdioMCPTransport: MCPTransport {
    public init() {}

    public func nextMessage() async -> Data? {
        // readLine blocks until a line or EOF; detached so the async loop stays cancellable.
        await Task.detached { readLine(strippingNewline: true) }.value.map { Data($0.utf8) }
    }

    public func send(_ message: Data) throws {
        FileHandle.standardOutput.write(message)
        FileHandle.standardOutput.write(Data("\n".utf8))
    }
}

/// In-memory transport for tests (SPEC-016 §6): fed messages in, collects the replies.
public final class InMemoryMCPTransport: MCPTransport {
    private struct State {
        var incoming: [Data] = []
        var sent: [Data] = []
    }

    private let state: Mutex<State>

    public init() {
        state = Mutex(State())
    }

    public init(messages: [String]) {
        state = Mutex(State(incoming: messages.map { Data($0.utf8) }))
    }

    public func push(_ message: String) {
        state.withLock { $0.incoming.append(Data(message.utf8)) }
    }

    /// Every reply the server sent, decoded as JSON objects.
    public var sentMessages: [[String: JSONValue]] {
        state.withLock { state in
            state.sent.compactMap { try? JSONDecoder().decode(JSONValue.self, from: $0).objectValue }
        }
    }

    public func nextMessage() async -> Data? {
        state.withLock { $0.incoming.isEmpty ? nil : $0.incoming.removeFirst() }
    }

    public func send(_ message: Data) {
        state.withLock { $0.sent.append(message) }
    }
}
