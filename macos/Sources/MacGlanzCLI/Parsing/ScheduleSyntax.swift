// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// `schedule set --every 1d [--launchd]` / `remove` / `status` (SPEC-013 REQ-AUT-01/02).
enum ScheduleSyntax: CommandSyntax {
    static let name = "schedule"

    static func parse(_ rest: inout Arguments) throws(UsageError) -> CLICommand {
        guard let action = rest.nextPositional() else {
            throw UsageError("'schedule' needs set, remove or status.")
        }
        switch action {
        case "set":
            var every: String?
            var launchd = false
            var json = false
            while let option = try rest.nextOption() {
                switch option {
                case "--every": every = try rest.value(for: option)
                case "--launchd": launchd = true
                case "--json": json = true
                default: throw rest.unknown(option)
                }
            }
            guard let every else { throw UsageError("'schedule set' needs --every <interval>, e.g. 1d.") }
            return .schedule(.set(everySeconds: try intervalSeconds(every), launchd: launchd, json: json))
        case "remove":
            let json = try rest.flags(allowed: ["--json"]).contains("--json")
            return .schedule(.remove(json: json))
        case "status":
            let json = try rest.flags(allowed: ["--json"]).contains("--json")
            return .schedule(.status(json: json))
        default:
            throw UsageError("Unknown 'schedule' action '\(action)'. Use set, remove or status.")
        }
    }

    /// `--every 1d`: seconds, minutes, hours or days (1d = 86 400 s).
    private static func intervalSeconds(_ text: String) throws(UsageError) -> Int {
        let trimmed = text.lowercased()
        let multipliers: [(suffix: String, seconds: Int)] = [("d", 86_400), ("h", 3_600), ("m", 60), ("s", 1)]
        for (suffix, seconds) in multipliers where trimmed.hasSuffix(suffix) {
            // `Int(exactly:)` refuses what does not fit; a plain `Int(_:)` would crash on it.
            if let number = Double(trimmed.dropLast(suffix.count)),
               let total = Int(exactly: (number * Double(seconds)).rounded()), total > 0 {
                return total
            }
        }
        throw UsageError("'\(text)' is not an interval: use e.g. 30m, 12h, 1d, 7d.")
    }
}
