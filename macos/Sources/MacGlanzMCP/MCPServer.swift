// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// The MCP server (SPEC-016): stdio JSON-RPC 2.0, announcing `tools`, `resources` and `prompts`
/// on `initialize` (REQ-MCP-01). No network listener, no credentials, no telemetry (REQ-MCP-02).
public struct MCPServer: Sendable {
    public static let protocolVersion = "2025-06-18"
    public static let serverName = "macglanz-mcp"
    public static let serverVersion = AppConstants.version

    private let router: ToolRouter
    private let services: MCPServices

    public init(services: MCPServices, confirmations: ConfirmationService = ConfirmationService()) {
        self.services = services
        self.router = ToolRouter(services: services, confirmations: confirmations)
    }

    /// Runs until the input ends: one line in, at most one line out (notifications get none).
    public func loop(transport: any MCPTransport) async throws {
        while let message = try await transport.nextMessage() {
            if let reply = try await handle(message) {
                try transport.send(reply)
            }
        }
    }

    /// Handles one message; nil when it is a notification (no id) or unparseable without an id.
    public func handle(_ message: Data) async throws -> Data? {
        let request: JSONRPC.Request
        do {
            request = try JSONRPC.parse(message)
        } catch let error as NSError {
            // Without an id there is nobody to answer; with one, a parse error still gets a reply.
            let raw = try? JSONDecoder().decode(JSONValue.self, from: message)
            let text = String(bytes: message, encoding: .utf8) ?? ""
            let id = Self.requestID(in: raw) ?? Self.requestID(inText: text)
            guard let id else { return nil }
            return JSONRPC.encode(JSONRPC.failure(id, error.code, error.localizedDescription))
        }
        let reply: [String: JSONValue]
        do {
            reply = try await dispatch(request)
        } catch let error as MCPError {
            reply = JSONRPC.failure(request.id, error.code, error.rpcMessage)
        } catch {
            reply = JSONRPC.failure(request.id, JSONRPC.internalError, String(describing: error))
        }
        // Notifications (no id) are processed but never answered.
        guard request.id != nil else { return nil }
        return JSONRPC.encode(reply)
    }

    private static func requestID(in raw: JSONValue?) -> JSONRPC.MessageID? {
        guard case .object(let object)? = raw else { return nil }
        switch object["id"] {
        case .string(let value)?: return .string(value)
        case .int(let value)?: return .int(value)
        default: return nil
        }
    }

    /// Best-effort id scan of malformed JSON, so a parse error can still be answered (REQ-MCP-10).
    private static func requestID(inText text: String) -> JSONRPC.MessageID? {
        let nsText = text as NSString
        let range = NSRange(location: 0, length: nsText.length)
        let stringPattern = "\"id\"\\s*:\\s*\"([^\"]+)\""
        if let match = try? NSRegularExpression(pattern: stringPattern).firstMatch(in: text, range: range),
           match.numberOfRanges > 1 {
            return .string(nsText.substring(with: match.range(at: 1)))
        }
        let intPattern = "\"id\"\\s*:\\s*(-?\\d+)"
        if let match = try? NSRegularExpression(pattern: intPattern).firstMatch(in: text, range: range),
           match.numberOfRanges > 1, let value = Int64(nsText.substring(with: match.range(at: 1))) {
            return .int(value)
        }
        return nil
    }

    private func dispatch(_ request: JSONRPC.Request) async throws -> [String: JSONValue] {
        switch request.method {
        case "initialize":
            return JSONRPC.result(request.id, [
                "protocolVersion": .string(Self.protocolVersion),
                "capabilities": ["tools": ["listChanged": false], "resources": [:], "prompts": [:]],
                "serverInfo": ["name": .string(Self.serverName), "version": .string(Self.serverVersion)]
            ])
        case "ping":
            return JSONRPC.result(request.id, [:])
        case "tools/list":
            return JSONRPC.result(request.id, ["tools": .array(Self.toolCatalog.map { .object($0) })])
        case "tools/call":
            return JSONRPC.result(request.id, try await callTool(request.params))
        case "resources/list":
            return JSONRPC.result(request.id, ["resources": .array(Self.resourceCatalog.map { .object($0) })])
        case "resources/read":
            return JSONRPC.result(request.id, try await readResource(request.params))
        case "prompts/list":
            return JSONRPC.result(request.id, ["prompts": .array(Self.promptCatalog.map { .object($0) })])
        case "prompts/get":
            return JSONRPC.result(request.id, try prompt(request.params))
        default:
            if request.method.hasPrefix("notifications/") {
                // A notification: handled (nothing to do), never answered.
                return [:]
            }
            throw MCPError("METHOD_NOT_FOUND", "Unknown method '\(request.method)'.", code: JSONRPC.methodNotFound)
        }
    }

    private func callTool(_ params: [String: JSONValue]) async throws -> [String: JSONValue] {
        guard let name = params["name"]?.stringValue else {
            throw MCPError("INVALID_PARAMS", "tools/call needs a tool name.", code: JSONRPC.invalidParams)
        }
        let arguments = params["arguments"]?.objectValue ?? [:]
        let text = try await router.call(name, arguments)
        return ["content": [["type": "text", "text": .string(text)]]]
    }

    private func readResource(_ params: [String: JSONValue]) async throws -> [String: JSONValue] {
        guard let uri = params["uri"]?.stringValue else {
            throw MCPError("INVALID_PARAMS", "resources/read needs a uri.", code: JSONRPC.invalidParams)
        }
        guard let resource = MCPResource.all.first(where: { $0.uri == uri }) else {
            throw MCPError("RESOURCE_NOT_FOUND", "Unknown resource '\(uri)'.", code: JSONRPC.invalidParams)
        }
        let text = try await resource.read(router, services.cleaning.history)
        return ["contents": [["uri": .string(uri), "mimeType": "application/json", "text": .string(text)]]]
    }

    private func prompt(_ params: [String: JSONValue]) throws -> [String: JSONValue] {
        guard let name = params["name"]?.stringValue else {
            throw MCPError("INVALID_PARAMS", "prompts/get needs a name.", code: JSONRPC.invalidParams)
        }
        guard let prompt = MCPPrompt.all.first(where: { $0.name == name }) else {
            throw MCPError("PROMPT_NOT_FOUND", "Unknown prompt '\(name)'.", code: JSONRPC.invalidParams)
        }
        return ["messages": [["role": "user", "content": ["type": "text", "text": .string(prompt.text)]]]]
    }

    // MARK: Catalogs (announced on initialize, listed by */list)

    public static var toolCatalog: [[String: JSONValue]] { MCPToolList.all.map { $0.declaration.catalogEntry } }

    public static var resourceCatalog: [[String: JSONValue]] {
        MCPResource.all.map { ["uri": .string($0.uri), "name": .string($0.name), "mimeType": "application/json"] }
    }

    public static var promptCatalog: [[String: JSONValue]] {
        MCPPrompt.all.map { ["name": .string($0.name), "description": .string($0.description)] }
    }
}
