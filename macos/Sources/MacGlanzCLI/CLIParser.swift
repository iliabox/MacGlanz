// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Turns the arguments after the program name into a `CLICommand` (SPEC-011 §5: no dependency).
public enum CLIParser {
    public static func parse(_ arguments: [String], currentDirectory: URL, homeDirectory: URL) throws(UsageError) -> CLICommand {
        guard let name = arguments.first else { return .help }
        var rest = Arguments(Array(arguments.dropFirst()), command: name, currentDirectory: currentDirectory, homeDirectory: homeDirectory)
        switch name {
        case "help", "--help", "-h": return .help
        case "scan": return .scan(try scanOptions(&rest))
        case "clean": return .clean(try cleanOptions(&rest))
        case "duplicates": return .duplicates(try duplicatesOptions(&rest))
        case "uninstall": return .uninstall(try uninstallOptions(&rest))
        case "rules": return .rules(try rules(&rest))
        case "config": return .config(try configCommand(&rest))
        case "health": return .health(json: try rest.flags(allowed: ["--json"]).contains("--json"))
        case "history": return .history(json: try rest.flags(allowed: ["--json"]).contains("--json"))
        case "audit": return .audit(try auditCommand(&rest))
        default: return try parseAgentCommand(name, &rest)
        }
    }

    /// `audit export [--json|--pdf] [--output <path>]` (SPEC-014 REQ-AUD-05).
    private static func auditCommand(_ rest: inout Arguments) throws(UsageError) -> AuditAction {
        guard let action = rest.nextPositional() else {
            throw UsageError("'audit' needs export.")
        }
        guard action == "export" else {
            throw UsageError("Unknown 'audit' action '\(action)'. Use export.")
        }
        var format: AuditExportFormat = .json
        var output: URL?
        while let option = try rest.nextOption() {
            switch option {
            case "--json": format = .json
            case "--pdf": format = .pdf
            case "--output": output = rest.url(try rest.value(for: option), isDirectory: false)
            default: throw rest.unknown(option)
            }
        }
        return .export(format: format, output: output)
    }

    /// `undo`, `policy`, `cancel` and the unknown-command error.
    private static func parseAgentCommand(_ name: String, _ rest: inout Arguments) throws(UsageError) -> CLICommand {
        switch name {
        case "undo": return try undo(&rest)
        case "policy": return .policy(try policy(&rest))
        case "cancel": return .cancel(code: try approvalCode(&rest))
        case "schedule": return .schedule(try scheduleCommand(&rest))
        default:
            throw UsageError("Unknown command '\(name)'.")
        }
    }

    private static func scanOptions(_ rest: inout Arguments) throws(UsageError) -> ScanOptions {
        var options = (module: ScanOptions.allModules, root: URL?.none, minSize: Int64(0), json: false, strict: false)
        while let option = try rest.nextOption() {
            switch option {
            case "--module": options.module = try rest.value(for: option)
            case "--tmp": options.module = ScanOptions.tmpModule
            case "--root": options.root = rest.url(try rest.value(for: option), isDirectory: true)
            case "--min-size": options.minSize = try byteCount(try rest.value(for: option))
            case "--json": options.json = true
            case "--strict": options.strict = true
            default: throw rest.unknown(option)
            }
        }
        return ScanOptions(
            module: options.module, root: options.root, minSize: options.minSize, json: options.json, strict: options.strict
        )
    }

    private static func cleanOptions(_ rest: inout Arguments) throws(UsageError) -> CleanOptions {
        var options = (report: String?.none, dryRun: false, yes: false, json: false)
        while let option = try rest.nextOption() {
            switch option {
            case "--report": options.report = try rest.value(for: option)
            case "--dry-run": options.dryRun = true
            case "--yes": options.yes = true
            case "--json": options.json = true
            default: throw rest.unknown(option)
            }
        }
        guard let report = options.report else { throw UsageError("'clean' needs --report <file|id>.") }
        if options.dryRun && options.yes { throw UsageError("Use either --dry-run or --yes, not both.") }
        return CleanOptions(report: report, dryRun: options.dryRun, yes: options.yes, json: options.json)
    }

    private static func duplicatesOptions(_ rest: inout Arguments) throws(UsageError) -> DuplicatesOptions {
        var options = (root: URL?.none, minSize: Int64(0), json: false)
        while let option = try rest.nextOption() {
            switch option {
            case "--root": options.root = rest.url(try rest.value(for: option), isDirectory: true)
            case "--min-size": options.minSize = try byteCount(try rest.value(for: option))
            case "--json": options.json = true
            default: throw rest.unknown(option)
            }
        }
        return DuplicatesOptions(root: options.root, minSize: options.minSize, json: options.json)
    }

    private static func uninstallOptions(_ rest: inout Arguments) throws(UsageError) -> UninstallOptions {
        guard let bundleID = rest.nextPositional() else {
            throw UsageError("'uninstall' needs a bundle id, e.g. 'uninstall com.example.App'.")
        }
        var yes = false
        var json = false
        while let option = try rest.nextOption() {
            switch option {
            case "--yes": yes = true
            case "--json": json = true
            default: throw rest.unknown(option)
            }
        }
        return UninstallOptions(bundleID: bundleID, yes: yes, json: json)
    }

    /// `config show [--json]` / `config validate [--file <path>] [--json]` (SPEC-020 REQ-MDM-05).
    private static func configCommand(_ rest: inout Arguments) throws(UsageError) -> ConfigAction {
        guard let action = rest.nextPositional() else {
            throw UsageError("'config' needs show or validate.")
        }
        switch action {
        case "show":
            let json = try rest.flags(allowed: ["--json"]).contains("--json")
            return .show(json: json)
        case "validate":
            var file: URL?
            var json = false
            while let option = try rest.nextOption() {
                switch option {
                case "--file": file = rest.url(try rest.value(for: option), isDirectory: false)
                case "--json": json = true
                default: throw rest.unknown(option)
                }
            }
            return .validate(file: file, json: json)
        default:
            throw UsageError("Unknown 'config' action '\(action)'. Use show or validate.")
        }
    }

    /// `rules list [--json]` / `rules validate [--json]` (SPEC-011 REQ-CLI-06).
    private static func rules(_ rest: inout Arguments) throws(UsageError) -> RulesAction {
        guard let action = rest.nextPositional() else {
            throw UsageError("'rules' needs list or validate.")
        }
        let json = try rest.flags(allowed: ["--json"]).contains("--json")
        switch action {
        case "list": return .list(json: json)
        case "validate": return .validate(json: json)
        default: throw UsageError("Unknown 'rules' action '\(action)'. Use list or validate.")
        }
    }

    private static func undo(_ rest: inout Arguments) throws(UsageError) -> CLICommand {
        guard let text = rest.nextPositional() else {
            throw UsageError("'undo' needs an operation id (see 'macglanz-cli history').")
        }
        let json = try rest.flags(allowed: ["--json"]).contains("--json")
        guard let id = UUID(uuidString: text) else { throw UsageError("'\(text)' is not an operation id.") }
        return .undo(operationID: id, json: json)
    }

    private static func byteCount(_ text: String) throws(UsageError) -> Int64 {
        guard let value = Int64(text), value >= 0 else {
            throw UsageError("'--min-size' must be a whole number of bytes, not '\(text)'.")
        }
        return value
    }

    /// `policy allow --rules safe --cap 10GB [--label …]` / `policy list` / `policy revoke <id>` (SPEC-016 REQ-MCP-13).
    private static func policy(_ rest: inout Arguments) throws(UsageError) -> PolicyAction {
        guard let action = rest.nextPositional() else {
            throw UsageError("'policy' needs allow, list or revoke.")
        }
        switch action {
        case "list":
            _ = try rest.flags(allowed: [])
            return .list
        case "revoke":
            guard let id = rest.nextPositional() else {
                throw UsageError("'policy revoke' needs a policy id (see 'macglanz-cli policy list').")
            }
            _ = try rest.flags(allowed: [])
            return .revoke(id: id)
        case "allow":
            return try policyAllow(&rest)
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

    /// `schedule set --every 1d [--launchd]` / `remove` / `status` (SPEC-013 REQ-AUT-01/02).
    private static func scheduleCommand(_ rest: inout Arguments) throws(UsageError) -> ScheduleAction {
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
            return .set(everySeconds: try intervalSeconds(every), launchd: launchd, json: json)
        case "remove":
            let json = try rest.flags(allowed: ["--json"]).contains("--json")
            return .remove(json: json)
        case "status":
            let json = try rest.flags(allowed: ["--json"]).contains("--json")
            return .status(json: json)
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

/// The arguments still to read, in order.
private struct Arguments {
    private var remaining: ArraySlice<String>
    private let command: String
    private let currentDirectory: URL
    private let homeDirectory: URL

    init(_ arguments: [String], command: String, currentDirectory: URL, homeDirectory: URL) {
        self.remaining = arguments[...]
        self.command = command
        self.currentDirectory = currentDirectory
        self.homeDirectory = homeDirectory
    }

    /// The next `--option`; anything else left over is an error.
    mutating func nextOption() throws(UsageError) -> String? {
        guard let next = remaining.popFirst() else { return nil }
        guard next.hasPrefix("-") else { throw UsageError("Unexpected argument '\(next)'.") }
        return next
    }

    mutating func nextPositional() -> String? {
        guard let next = remaining.first, !next.hasPrefix("-") else { return nil }
        return remaining.popFirst()
    }

    mutating func value(for option: String) throws(UsageError) -> String {
        guard let value = remaining.popFirst() else { throw UsageError("Option '\(option)' needs a value.") }
        return value
    }

    /// Reads the rest as on/off flags from `allowed`.
    mutating func flags(allowed: Set<String>) throws(UsageError) -> Set<String> {
        var found: Set<String> = []
        while let option = try nextOption() {
            guard allowed.contains(option) else { throw unknown(option) }
            found.insert(option)
        }
        return found
    }

    func unknown(_ option: String) -> UsageError {
        UsageError("Unknown option '\(option)' for '\(command)'.")
    }

    /// Relative paths start from the current folder, `~` from the home folder, like a shell.
    func url(_ text: String, isDirectory: Bool) -> URL {
        let hint: URL.DirectoryHint = isDirectory ? .isDirectory : .notDirectory
        if text == "~" || text.hasPrefix("~/") {
            return text == "~" ? homeDirectory : homeDirectory.appending(path: String(text.dropFirst(2)), directoryHint: hint)
        }
        return URL(filePath: text, directoryHint: hint, relativeTo: currentDirectory).absoluteURL
    }
}
