// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Process exit status (SPEC-011 REQ-CLI-07).
public enum ExitCode: Int32, Sendable {
    case success = 0
    /// Something went wrong while running.
    case failure = 1
    /// The command line itself was wrong.
    case usage = 2
}

/// A command line the user got wrong; its message goes to stderr with the usage text.
public struct UsageError: Error, Equatable, Sendable {
    public let message: String

    public init(_ message: String) {
        self.message = message
    }
}

public struct ScanOptions: Equatable, Sendable {
    /// Runs every module, like Smart Scan in the app.
    public static let allModules = "smart-scan"
    /// SPEC-021: only the temporary-files module.
    public static let tmpModule = "tmp"

    public let module: String
    /// Replaces the module's folders (for `junk`, the home folder its rules start from).
    public let root: URL?
    public let minSize: Int64
    public let json: Bool
    /// Warnings (e.g. missing Full Disk Access) become exit 1 instead of a partial success.
    public let strict: Bool

    public init(module: String, root: URL?, minSize: Int64, json: Bool, strict: Bool = false) {
        self.module = module
        self.root = root
        self.minSize = minSize
        self.json = json
        self.strict = strict
    }
}

public struct CleanOptions: Equatable, Sendable {
    /// A `ScanReport` JSON file, as `macglanz-cli scan --json` writes it, or a stored report id.
    public let report: String
    public let dryRun: Bool
    /// Replaces the confirmation question, for scripts.
    public let yes: Bool
    public let json: Bool

    public init(report: String, dryRun: Bool, yes: Bool, json: Bool) {
        self.report = report
        self.dryRun = dryRun
        self.yes = yes
        self.json = json
    }
}

/// `macglanz-cli duplicates` (SPEC-011 REQ-CLI-01): the same finder as the app (SPEC-006).
public struct DuplicatesOptions: Equatable, Sendable {
    public let root: URL?
    public let minSize: Int64
    public let json: Bool

    public init(root: URL?, minSize: Int64, json: Bool) {
        self.root = root
        self.minSize = minSize
        self.json = json
    }
}

/// `macglanz-cli uninstall <bundle-id>` (SPEC-011 REQ-CLI-04).
public struct UninstallOptions: Equatable, Sendable {
    public let bundleID: String
    public let yes: Bool
    public let json: Bool
    /// Move the leftovers that are otherwise kept too: found by name only, or another app's as well.
    public let allLeftovers: Bool

    public init(bundleID: String, yes: Bool, json: Bool, allLeftovers: Bool = false) {
        self.bundleID = bundleID
        self.yes = yes
        self.json = json
        self.allLeftovers = allLeftovers
    }
}

/// `macglanz-cli rules list|validate` (SPEC-011 REQ-CLI-06).
public enum RulesAction: Equatable, Sendable {
    case list(json: Bool)
    case validate(json: Bool)
}

/// What the user asked `macglanz-cli` to do (SPEC-011 REQ-CLI-01, SPEC-016 §5).
public enum CLICommand: Equatable, Sendable {
    case help
    case scan(ScanOptions)
    case clean(CleanOptions)
    case duplicates(DuplicatesOptions)
    case uninstall(UninstallOptions)
    case rules(RulesAction)
    case health(json: Bool)
    case history(json: Bool)
    case undo(operationID: UUID, json: Bool)
    case policy(PolicyAction)
    /// Cancels a pending agent action (SPEC-016): `macglanz-cli cancel GLZ-XXXX`.
    case cancel(code: String)
    /// `macglanz-cli audit export [--json|--pdf] [--output <path>]` (SPEC-014 REQ-AUD-05).
    case audit(AuditAction)
    /// `macglanz-cli schedule set|remove|status` (SPEC-013 REQ-AUT-01/02).
    case schedule(ScheduleAction)
    /// `macglanz-cli config show|validate` (SPEC-020 REQ-MDM-05).
    case config(ConfigAction)
}

/// `macglanz-cli config …` — the effective configuration and its sources (SPEC-020).
public enum ConfigAction: Equatable, Sendable {
    /// `config show [--json]`
    case show(json: Bool)
    /// `config validate [--file <path>] [--json]`; the default file is the managed-config location.
    case validate(file: URL?, json: Bool)
}

/// `macglanz-cli schedule …` — the scan schedule and its per-user launchd job (SPEC-013 REQ-AUT-02).
public enum ScheduleAction: Equatable, Sendable {
    /// `schedule set --every <interval> [--launchd] [--json]`
    case set(everySeconds: Int, launchd: Bool, json: Bool)
    /// `schedule remove [--json]`
    case remove(json: Bool)
    /// `schedule status [--json]`
    case status(json: Bool)
}

/// `macglanz-cli audit …` — the audit log (SPEC-014).
public enum AuditAction: Equatable, Sendable {
    /// `audit export [--json|--pdf] [--output <path>]`; JSON to stdout unless --output is given.
    case export(format: AuditExportFormat, output: URL?)
}

public enum AuditExportFormat: Equatable, Sendable {
    case json
    case pdf
}

/// `macglanz-cli policy …` — the pre-authorized local policies for AI agents (REQ-MCP-13).
public enum PolicyAction: Equatable, Sendable {
    /// `policy allow --rules safe --cap <bytes> [--label <text>]`
    case allow(rules: String, capBytes: Int64, label: String)
    case list
    /// `policy revoke <policy-id>`
    case revoke(id: String)
}
