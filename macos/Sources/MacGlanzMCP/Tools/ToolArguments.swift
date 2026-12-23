// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// A call's arguments (REQ-MCP-10: malformed input is an error, never a partial action).
struct ToolArguments: Sendable {
    private let values: [String: JSONValue]

    init(_ values: [String: JSONValue]) {
        self.values = values
    }

    func string(_ key: String) throws -> String? {
        guard let value = values[key] else { return nil }
        guard let text = value.stringValue else {
            throw MCPError("INVALID_PARAMS", "'\(key)' must be a string.", code: JSONRPC.invalidParams)
        }
        return text
    }

    func stringArray(_ key: String) throws -> [String]? {
        guard let value = values[key] else { return nil }
        guard let array = value.arrayValue, array.allSatisfy({ $0.stringValue != nil }) else {
            throw MCPError("INVALID_PARAMS", "'\(key)' must be an array of strings.", code: JSONRPC.invalidParams)
        }
        return array.compactMap { $0.stringValue }
    }

    /// Full folder paths, each once. The server's own working folder means nothing to the agent, so a
    /// relative path is an error.
    func folders(_ key: String, homeDirectory: URL) throws -> [URL] {
        var seen = Set<String>()
        return try (stringArray(key) ?? []).compactMap { text in
            let home = PathMath.path(of: homeDirectory)
            let path = text == "~" || text.hasPrefix("~/") ? home + text.dropFirst() : text
            guard path.hasPrefix("/"), !path.split(separator: "/").contains("..") else {
                throw MCPError("INVALID_PARAMS", "'\(key)' needs full folder paths, not '\(text)'.", code: JSONRPC.invalidParams)
            }
            let folder = URL(filePath: PathMath.normalized(path), directoryHint: .isDirectory)
            return seen.insert(PathMath.path(of: folder)).inserted ? folder : nil
        }
    }

    func int64(_ key: String) throws -> Int64? {
        guard let value = values[key] else { return nil }
        guard let number = value.intValue else {
            throw MCPError("INVALID_PARAMS", "'\(key)' must be a number that fits in 64 bits.", code: JSONRPC.invalidParams)
        }
        return number
    }
}
