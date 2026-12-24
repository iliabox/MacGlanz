// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

enum ScanSyntax: CommandSyntax {
    static let name = "scan"

    static func parse(_ rest: inout Arguments) throws(UsageError) -> CLICommand {
        var options = (module: ScanOptions.allModules, root: URL?.none, minSize: Int64(0), json: false, strict: false)
        while let option = try rest.nextOption() {
            switch option {
            case "--module": options.module = try rest.value(for: option)
            case "--tmp": options.module = ScanOptions.tmpModule
            case "--root": options.root = rest.url(try rest.value(for: option), isDirectory: true)
            case "--min-size": options.minSize = try rest.byteCount(try rest.value(for: option))
            case "--json": options.json = true
            case "--strict": options.strict = true
            default: throw rest.unknown(option)
            }
        }
        return .scan(ScanOptions(
            module: options.module, root: options.root, minSize: options.minSize, json: options.json, strict: options.strict
        ))
    }
}

enum CleanSyntax: CommandSyntax {
    static let name = "clean"

    static func parse(_ rest: inout Arguments) throws(UsageError) -> CLICommand {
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
        return .clean(CleanOptions(report: report, dryRun: options.dryRun, yes: options.yes, json: options.json))
    }
}

enum DuplicatesSyntax: CommandSyntax {
    static let name = "duplicates"

    static func parse(_ rest: inout Arguments) throws(UsageError) -> CLICommand {
        var options = (root: URL?.none, minSize: Int64(0), json: false)
        while let option = try rest.nextOption() {
            switch option {
            case "--root": options.root = rest.url(try rest.value(for: option), isDirectory: true)
            case "--min-size": options.minSize = try rest.byteCount(try rest.value(for: option))
            case "--json": options.json = true
            default: throw rest.unknown(option)
            }
        }
        return .duplicates(DuplicatesOptions(root: options.root, minSize: options.minSize, json: options.json))
    }
}

enum UninstallSyntax: CommandSyntax {
    static let name = "uninstall"

    static func parse(_ rest: inout Arguments) throws(UsageError) -> CLICommand {
        guard let bundleID = rest.nextPositional() else {
            throw UsageError("'uninstall' needs a bundle id, e.g. 'uninstall com.example.App'.")
        }
        var yes = false
        var json = false
        var allLeftovers = false
        while let option = try rest.nextOption() {
            switch option {
            case "--yes": yes = true
            case "--json": json = true
            case "--all-leftovers": allLeftovers = true
            default: throw rest.unknown(option)
            }
        }
        return .uninstall(UninstallOptions(bundleID: bundleID, yes: yes, json: json, allLeftovers: allLeftovers))
    }
}

enum UndoSyntax: CommandSyntax {
    static let name = "undo"

    static func parse(_ rest: inout Arguments) throws(UsageError) -> CLICommand {
        guard let text = rest.nextPositional() else {
            throw UsageError("'undo' needs an operation id (see 'macglanz-cli history').")
        }
        let json = try rest.flags(allowed: ["--json"]).contains("--json")
        guard let id = UUID(uuidString: text) else { throw UsageError("'\(text)' is not an operation id.") }
        return .undo(operationID: id, json: json)
    }
}
