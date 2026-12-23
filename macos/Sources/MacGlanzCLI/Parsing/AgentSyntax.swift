// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// `policy allow --rules safe --cap 10GB [--label …]` / `policy list` / `policy revoke <id>` (SPEC-016 REQ-MCP-13).
enum PolicySyntax: CommandSyntax {
    static let name = "policy"

    static func parse(_ rest: inout Arguments) throws(UsageError) -> CLICommand {
        guard let action = rest.nextPositional() else {
            throw UsageError("'policy' needs allow, list or revoke.")
        }
        switch action {
        case "list":
            _ = try rest.flags(allowed: [])
            return .policy(.list)
        case "revoke":
            guard let id = rest.nextPositional() else {
                throw UsageError("'policy revoke' needs a policy id (see 'macglanz-cli policy list').")
            }
            _ = try rest.flags(allowed: [])
            return .policy(.revoke(id: id))
        case "allow":
            return .policy(try policyAllow(&rest))
        default:
            throw UsageError("Unknown 'policy' action '\(action)'. Use allow, list or revoke.")
        }
    }

    private static func policyAllow(_ rest: inout Arguments) throws(UsageError) -> PolicyAction {
        var rules = "safe"
        var capText: String?
        var label = "agent policy"
        while let option = try rest.nextOption() {
            switch option {
            case "--rules": rules = try rest.value(for: option)
            case "--cap": capText = try rest.value(for: option)
            case "--label": label = try rest.value(for: option)
            default: throw rest.unknown(option)
            }
        }
        guard let capText else { throw UsageError("'policy allow' needs --cap <bytes> (e.g. 10GB).") }
        guard rules == "safe" else {
            throw UsageError("Only --rules safe is allowed: the engine must stay able to refuse anything unsafe.")
        }
        return .allow(rules: rules, capBytes: try byteSize(capText), label: label)
    }

    /// `--cap 10GB`: plain bytes, or a number with an optional K/M/G (1 GB = 1_000_000_000 bytes).
    private static func byteSize(_ text: String) throws(UsageError) -> Int64 {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let multipliers: [(suffix: String, multiplier: Int64)] = [
            ("GB", 1_000_000_000), ("MB", 1_000_000), ("KB", 1_000),
            ("G", 1_000_000_000), ("M", 1_000_000), ("K", 1_000), ("B", 1)
        ]
        for (suffix, multiplier) in multipliers {
            if trimmed.hasSuffix(suffix), let number = Double(trimmed.dropLast(suffix.count)) {
                // `exactly:` gives nil for a size that does not fit, NaN and infinity.
                guard let value = Int64(exactly: (number * Double(multiplier)).rounded(.towardZero)), value >= 0 else { break }
                return value
            }
        }
        if let value = Int64(trimmed), value >= 0 { return value }
        throw UsageError("'\(text)' is not a size: use bytes or a number with K, M or G, e.g. 10GB.")
    }
}

enum CancelSyntax: CommandSyntax {
    static let name = "cancel"

    static func parse(_ rest: inout Arguments) throws(UsageError) -> CLICommand {
        .cancel(code: try approvalCode(&rest))
    }

    /// `cancel GLZ-XXXX` (SPEC-016 §5).
    private static func approvalCode(_ rest: inout Arguments) throws(UsageError) -> String {
        guard let code = rest.nextPositional() else {
            throw UsageError("'cancel' needs the code shown in MacGlanz, e.g. 'cancel GLZ-ABCD'.")
        }
        _ = try rest.flags(allowed: [])
        let pattern = "^GLZ-[A-Z2-9]{4}$"
        guard code.range(of: pattern, options: .regularExpression) != nil else {
            throw UsageError("'\(code)' is not an approval code (format GLZ-XXXX).")
        }
        return code
    }
}
