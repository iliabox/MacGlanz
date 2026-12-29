// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import MacGlanzCore

/// A read-only resource, announced and served from one declaration.
struct MCPResource: Sendable {
    let uri: String
    let name: String
    let read: @Sendable (ToolRouter, any HistoryReading) async throws -> String

    static let all: [MCPResource] = [
        MCPResource(uri: "macglanz://health", name: "Health") { router, _ in try await router.call("health", [:]) },
        MCPResource(uri: "macglanz://history", name: "Clean history") { router, _ in try await router.call("history", [:]) },
        MCPResource(uri: "macglanz://report/latest", name: "Latest clean report") { _, history in
            let operations = (try? history.operations()) ?? []
            guard let latest = operations.sorted(by: { $0.startedAt > $1.startedAt }).first else { return "null" }
            return try MCPJSON.encode(latest)
        }
    ]
}
