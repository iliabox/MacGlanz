// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Synchronization

/// Whether the person said yes, in MacGlanz itself, to exactly this (SPEC-016 §5, REQ-MCP-13).
public protocol HumanApprovalChecking: Sendable {
    /// `key` is an `approvalKey`. False whenever the answer cannot be had.
    func isApproved(_ key: String) async -> Bool
}

/// The person's yes, kept in the memory of the running app and nowhere else: a file can be written
/// by any program that can write the person's files. Gone when the app quits.
public final class HumanApprovals: HumanApprovalChecking {
    private let granted = Mutex<Set<String>>([])

    public init() {}

    public func grant(_ key: String) {
        granted.withLock { _ = $0.insert(key) }
    }

    public func withdraw(_ key: String) {
        granted.withLock { _ = $0.remove(key) }
    }

    public func contains(_ key: String) -> Bool {
        granted.withLock { $0.contains(key) }
    }

    public func isApproved(_ key: String) async -> Bool {
        contains(key)
    }
}

/// Everything the person saw, written the same way on both sides: what is changed in a file after
/// the yes, or before it, is a different key.
private func canonicalKey(_ kind: String, _ value: some Encodable) -> String {
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    // These types always encode; an empty key is never granted.
    guard let data = try? encoder.encode(value), let text = String(bytes: data, encoding: .utf8) else { return "" }
    return kind + ":" + text
}

extension PendingAgentRequest {
    public var approvalKey: String { canonicalKey("request", self) }
}

extension AgentPolicy {
    public var approvalKey: String { canonicalKey("policy", self) }
}
