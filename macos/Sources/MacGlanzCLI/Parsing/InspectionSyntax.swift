// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

enum HealthSyntax: CommandSyntax {
    static let name = "health"

    static func parse(_ rest: inout Arguments) throws(UsageError) -> CLICommand {
        .health(json: try rest.flags(allowed: ["--json"]).contains("--json"))
    }
}

enum HistorySyntax: CommandSyntax {
    static let name = "history"

    static func parse(_ rest: inout Arguments) throws(UsageError) -> CLICommand {
        .history(json: try rest.flags(allowed: ["--json"]).contains("--json"))
    }
}

/// `rules list [--json]` / `rules validate [--json]` (SPEC-011 REQ-CLI-06).
enum RulesSyntax: CommandSyntax {
    static let name = "rules"

    static func parse(_ rest: inout Arguments) throws(UsageError) -> CLICommand {
        guard let action = rest.nextPositional() else {
            throw UsageError("'rules' needs list or validate.")
        }
        let json = try rest.flags(allowed: ["--json"]).contains("--json")
        switch action {
        case "list": return .rules(.list(json: json))
        case "validate": return .rules(.validate(json: json))
        default: throw UsageError("Unknown 'rules' action '\(action)'. Use list or validate.")
        }
    }
}

/// `config show [--json]` / `config validate [--file <path>] [--json]` (SPEC-020 REQ-MDM-05).
enum ConfigSyntax: CommandSyntax {
    static let name = "config"

    static func parse(_ rest: inout Arguments) throws(UsageError) -> CLICommand {
        guard let action = rest.nextPositional() else {
            throw UsageError("'config' needs show or validate.")
        }
        switch action {
        case "show":
            let json = try rest.flags(allowed: ["--json"]).contains("--json")
            return .config(.show(json: json))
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
            return .config(.validate(file: file, json: json))
        default:
            throw UsageError("Unknown 'config' action '\(action)'. Use show or validate.")
        }
    }
}

/// `audit export [--json|--pdf] [--output <path>]` (SPEC-014 REQ-AUD-05).
enum AuditSyntax: CommandSyntax {
    static let name = "audit"

    static func parse(_ rest: inout Arguments) throws(UsageError) -> CLICommand {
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
        return .audit(.export(format: format, output: output))
    }
}
