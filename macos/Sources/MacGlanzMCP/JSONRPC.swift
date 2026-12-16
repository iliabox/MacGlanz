// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// JSON-RPC 2.0 over the MCP stdio transport (REQ-MCP-01). The server speaks `JSONValue`
/// dictionaries, so a malformed message is always an error reply and never a partial action
/// (REQ-MCP-10).
public enum JSONRPC {
    public static let parseError = -32700
    public static let invalidRequest = -32600
    public static let methodNotFound = -32601
    public static let invalidParams = -32602
    public static let internalError = -32603
    /// Server errors in the MCP range; the message carries the stable name, e.g. CONFIRMATION_REQUIRED.
    public static let serverError = -32001

    /// A request id: MCP allows strings and integers (a notification has none).
    enum MessageID: Equatable, Sendable {
        case string(String)
        case int(Int64)

        var value: JSONValue {
            switch self {
            case .string(let text): .string(text)
            case .int(let number): .int(number)
            }
        }
    }

    struct Request {
        let id: MessageID?
        let method: String
        let params: [String: JSONValue]
    }

    /// Parses one line; throws with `parseError`/`invalidRequest` codes.
    static func parse(_ data: Data) throws -> Request {
        let value: JSONValue
        do {
            value = try JSONDecoder().decode(JSONValue.self, from: data)
        } catch {
            throw makeError(parseError, "Parse error: not a JSON object")
        }
        guard case .object(let object) = value else {
            throw makeError(parseError, "Parse error: not a JSON object")
        }
        guard case .string(let method)? = object["method"] else {
            throw makeError(invalidRequest, "Invalid request: missing method")
        }
        let id: MessageID?
        if let raw = object["id"] {
            switch raw {
            case .string(let text): id = .string(text)
            case .int(let number): id = .int(number)
            default: throw makeError(invalidRequest, "Invalid request: bad id")
            }
        } else {
            id = nil
        }
        let params: [String: JSONValue]
        if case .object(let objectParams)? = object["params"] {
            params = objectParams
        } else {
            params = [:]
        }
        return Request(id: id, method: method, params: params)
    }

    static func result(_ id: MessageID?, _ value: [String: JSONValue]) -> [String: JSONValue] {
        var response: [String: JSONValue] = ["jsonrpc": "2.0", "result": .object(value)]
        if let id { response["id"] = id.value }
        return response
    }

    static func failure(_ id: MessageID?, _ code: Int, _ message: String) -> [String: JSONValue] {
        var response: [String: JSONValue] = [
            "jsonrpc": "2.0",
            "error": ["code": .int(Int64(code)), "message": .string(message)]
        ]
        response["id"] = id?.value ?? .null
        return response
    }

    static func encode(_ object: [String: JSONValue]) -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return (try? encoder.encode(JSONValue.object(object))) ?? Data("{}".utf8)
    }

    private static func makeError(_ code: Int, _ message: String) -> NSError {
        NSError(domain: "macglanz.mcp", code: code, userInfo: [NSLocalizedDescriptionKey: message])
    }
}

/// A failure a tool reports through a JSON-RPC error; `name` is the stable machine-readable prefix
/// (e.g. `CONFIRMATION_REQUIRED: ...`).
struct MCPError: Error {
    let code: Int
    let name: String
    let message: String

    init(_ name: String, _ message: String, code: Int = JSONRPC.serverError) {
        self.code = code
        self.name = name
        self.message = message
    }

    var rpcMessage: String { "\(name): \(message)" }
}
