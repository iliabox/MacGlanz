// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// Where `macglanz-cli` writes and asks (SPEC-011 REQ-CLI-07/08): data on stdout, everything else on stderr.
public protocol Console: Sendable {
    /// Writes data to stdout.
    func write(_ text: String)
    /// Writes logs, warnings and errors to stderr.
    func log(_ text: String)
    /// Asks on stderr and reads one answer; nil when nobody can answer (not a terminal).
    func ask(_ question: String) -> String?
}

/// What the commands work with; the `macglanz-cli` executable builds the real ones.
public struct CLIServices: Sendable {
    public let modules: any ScanModuleProviding
    public let cleaner: any Cleaning
    public let history: any HistoryStore
    public let console: any Console
    public let readFile: @Sendable (URL) throws -> Data
    /// The audit log (SPEC-014): policy and approval changes are recorded there.
    public let audit: any AuditLogging
    /// Agent policies (SPEC-016 REQ-MCP-13) and the approval channel (SPEC-016 §5).
    public let policies: any AgentPolicyStoring
    public let approvals: any AgentApprovalBridging
    public let clock: any Clock
    /// The duplicate finder (SPEC-006) for `duplicates`; nil when not wired.
    public let duplicateFinder: (any DuplicateFinding)?
    /// Installed apps (SPEC-007) and their leftovers, for `uninstall`.
    public let appIndex: (any AppIndexing)?
    public let leftoverLocator: (any LeftoverLocating)?
    /// Which apps are running: `uninstall` refuses them, and refuses everything when this is not wired.
    public let runningApps: (any RunningAppControlling)?
    /// The health check (SPEC-008) for `health`.
    public let health: (any HealthChecking)?
    /// Stored scan reports, so `clean --report <id>` works (SPEC-011 §10).
    public let reportStore: (any ReportStore)?
    /// The bundled rules, for `rules list` and the audit fingerprint.
    public let loadRules: (@Sendable () throws -> RuleSet)?
    /// The rule files as (name, JSON) pairs, for `rules validate`.
    public let ruleFiles: (@Sendable () throws -> [(name: String, data: Data)])?
    /// Bundled + plugin rules with their origins and per-file errors, for `rules list|validate`
    /// (SPEC-019 REQ-RUL-14); nil when not wired.
    public let loadRulesWithPlugins: (@Sendable () throws -> PluginLoadResult)?
    /// The plugin rule files, for `rules validate` (SPEC-019); nil when not wired.
    public let pluginRuleFiles: (@Sendable () throws -> [PluginRuleFile])?
    /// The audit log read back, for `audit export` (SPEC-014 REQ-AUD-05); nil when not wired.
    public let auditLog: (any AuditLogStore)?
    /// Renders the audit report as PDF, for `audit export --pdf`; nil when not wired.
    public let reportRenderer: (any AuditReportRendering)?
    /// Writes bytes to a file, for `audit export --output`; nil when not wired.
    public let writeFile: (@Sendable (Data, URL) throws -> Void)?
    /// The app's version, printed into the audit report.
    public let appVersion: String
    /// The stored schedule, for `schedule set/remove` (SPEC-013); nil when not wired.
    public let preferences: (any PreferencesStore)?
    /// The managed config (SPEC-020): nil when not wired. In production `preferences` is the
    /// `ManagedPreferencesStore` decorator over this reader.
    public let managedConfig: (any ManagedConfigReading)?
    /// What the managed config allows a clean to do (SPEC-022 REQ-SEC-07).
    public let restrictions: CleanRestrictions
    /// Installs/removes the per-user launchd job (SPEC-013 REQ-AUT-02); nil in the MAS build.
    public let launchdJobs: (any LaunchdJobManaging)?
    /// This executable's path, used as the launchd job's program.
    public let programPath: String
    public let homeDirectory: URL
    /// Relative paths (e.g. `clean --report r.json`) start here, like a shell's.
    public let currentDirectory: URL

    public init(
        modules: any ScanModuleProviding, cleaner: any Cleaning, history: any HistoryStore, console: any Console,
        readFile: @escaping @Sendable (URL) throws -> Data,
        audit: any AuditLogging = NoAuditLog(),
        policies: any AgentPolicyStoring, approvals: any AgentApprovalBridging,
        clock: any Clock = SystemClock(),
        duplicateFinder: (any DuplicateFinding)? = nil,
        appIndex: (any AppIndexing)? = nil,
        leftoverLocator: (any LeftoverLocating)? = nil,
        runningApps: (any RunningAppControlling)? = nil,
        health: (any HealthChecking)? = nil,
        reportStore: (any ReportStore)? = nil,
        loadRules: (@Sendable () throws -> RuleSet)? = nil,
        ruleFiles: (@Sendable () throws -> [(name: String, data: Data)])? = nil,
        loadRulesWithPlugins: (@Sendable () throws -> PluginLoadResult)? = nil,
        pluginRuleFiles: (@Sendable () throws -> [PluginRuleFile])? = nil,
        auditLog: (any AuditLogStore)? = nil,
        reportRenderer: (any AuditReportRendering)? = nil,
        writeFile: (@Sendable (Data, URL) throws -> Void)? = nil,
        appVersion: String = "1.0",
        preferences: (any PreferencesStore)? = nil,
        managedConfig: (any ManagedConfigReading)? = nil,
        restrictions: CleanRestrictions = .none,
        launchdJobs: (any LaunchdJobManaging)? = nil,
        programPath: String = "/usr/local/bin/macglanz-cli",
        homeDirectory: URL = URL(filePath: "/"),
        currentDirectory: URL = URL(filePath: "/")
    ) {
        self.modules = modules
        self.cleaner = cleaner
        self.history = history
        self.console = console
        self.readFile = readFile
        self.audit = audit
        self.policies = policies
        self.approvals = approvals
        self.clock = clock
        self.duplicateFinder = duplicateFinder
        self.appIndex = appIndex
        self.leftoverLocator = leftoverLocator
        self.runningApps = runningApps
        self.health = health
        self.reportStore = reportStore
        self.loadRules = loadRules
        self.ruleFiles = ruleFiles
        self.loadRulesWithPlugins = loadRulesWithPlugins
        self.pluginRuleFiles = pluginRuleFiles
        self.auditLog = auditLog
        self.reportRenderer = reportRenderer
        self.writeFile = writeFile
        self.appVersion = appVersion
        self.preferences = preferences
        self.managedConfig = managedConfig
        self.restrictions = restrictions
        self.launchdJobs = launchdJobs
        self.programPath = programPath
        self.homeDirectory = homeDirectory
        self.currentDirectory = currentDirectory
    }
}

/// One plugin rule file as read for `rules validate` (SPEC-019): file name, full path, JSON.
public struct PluginRuleFile: Sendable {
    public let name: String
    public let path: String
    public let data: Data

    public init(name: String, path: String, data: Data) {
        self.name = name
        self.path = path
        self.data = data
    }
}

/// Why a command stopped: the message goes to stderr and decides the exit code.
enum CommandFailure: Error {
    case usage(String)
    case runtime(String)
}

/// Runs one `macglanz-cli` command line (SPEC-011).
public struct CommandLineTool: Sendable {
    private let services: CLIServices

    public init(services: CLIServices) {
        self.services = services
    }

    public func run(_ arguments: [String], currentDirectory: URL, homeDirectory: URL) async -> ExitCode {
        do {
            return try await execute(try CLIParser.parse(arguments, currentDirectory: currentDirectory, homeDirectory: homeDirectory))
        } catch let error as UsageError {
            return usage(error.message)
        } catch CommandFailure.usage(let message) {
            return usage(message)
        } catch CommandFailure.runtime(let message) {
            services.console.log("macglanz-cli: \(message)\n")
            return .failure
        } catch {
            services.console.log("macglanz-cli: \(String(describing: error))\n")
            return .failure
        }
    }

    private func execute(_ command: CLICommand) async throws -> ExitCode {
        switch command {
        case .help:
            services.console.write(Usage.text(modules: services.modules.moduleNames))
            return .success
        case .scan(let options): return try await ScanCommand(services: services).run(options)
        case .clean(let options): return try await CleanCommand(services: services).run(options)
        case .duplicates(let options): return try await DuplicatesCommand(services: services).run(options)
        case .uninstall(let options): return try await UninstallCommand(services: services).run(options)
        case .rules(let action): return try RulesCommand(services: services).run(action)
        case .config(let action): return try ConfigCommand(services: services).run(action)
        case .health(let json): return try HealthCommand(services: services).run(json: json)
        case .history(let json): return try HistoryCommand(services: services).run(json: json)
        case .undo(let id, let json): return try await UndoCommand(services: services).run(id, json: json)
        case .policy, .cancel, .audit, .schedule:
            return try await executeAgent(command)
        }
    }

    /// The agent-facing and audit commands, split out to keep `execute` simple.
    private func executeAgent(_ command: CLICommand) async throws -> ExitCode {
        switch command {
        case .policy(let action): return try PolicyCommand(services: services).run(action)
        case .cancel(let code): return try CancelCommand(services: services).run(code: code)
        case .audit(let action): return try AuditCommand(services: services).run(action)
        case .schedule(let action): return try ScheduleCommand(services: services).run(action)
        default: return .success
        }
    }

    private func usage(_ message: String) -> ExitCode {
        services.console.log("macglanz-cli: \(message)\nRun 'macglanz-cli --help' for usage.\n")
        return .usage
    }
}

enum Usage {
    static func text(modules: [String]) -> String {
        cleaning(modules: modules) + agent + footer
    }

    private static func cleaning(modules: [String]) -> String {
        """
        Usage: macglanz-cli <command> [options]

        Cleaning:
          macglanz-cli scan [--module <name>] [--root <path>] [--min-size <bytes>] [--json]
              Finds what can be cleaned. Modules: \(modules.joined(separator: ", ")).
              The default runs every module. --root replaces the home folder.
          macglanz-cli clean --report <file|id> [--dry-run | --yes] [--json]
              Moves the items of a report from 'scan --json' or a stored report id to the Trash.
              --dry-run only checks them; --yes skips the question, for scripts.
          macglanz-cli duplicates [--root <path>] [--min-size <bytes>] [--json]
              Finds files with identical content; the first copy is kept, the rest are offered.
          macglanz-cli uninstall <bundle-id> [--yes] [--json]
              Lists the app's leftovers, then with --yes moves the app and them to the Trash.
              Apple apps are never removed; a running app must be quit first.
          macglanz-cli rules list [--json]
              Lists the cleaning rules (bundled + plugin) with their source.
          macglanz-cli rules validate [--json]
              Checks every rule file, bundled and plugin (rules.d); exits 1 and prints
              the errors when one is invalid.
          macglanz-cli health [--json]
              Prints disk, memory and battery readings.
          macglanz-cli history [--json]
              Lists clean operations, newest first, with the actor (user, schedule, agent).
          macglanz-cli undo <operation-id> [--json]
              Puts back what an operation moved to the Trash.
          macglanz-cli audit export [--json|--pdf] [--output <path>]
              Exports the audit log with app version and rules fingerprint (SPEC-014 REQ-AUD-05).
              JSON goes to stdout unless --output is given; --pdf needs --output <path>.
          macglanz-cli config show [--json]
              Prints the effective configuration; every key says whether it comes from the
              managed config (managed-config.json / MDM) or from user defaults (SPEC-020).
          macglanz-cli config validate [--file <path>] [--json]
              Strictly validates a config file (default: the managed-config location);
              exits 1 and names the key when one key is invalid (SPEC-020 REQ-MDM-04).
          macglanz-cli schedule set --every <30m|12h|1d|7d> [--launchd] [--json]
              Stores the in-app scan schedule: 1d or 7d only. --launchd also installs a
              per-user launchd job (SPEC-013 REQ-AUT-02) that runs 'macglanz-cli scan' on
              any interval.
          macglanz-cli schedule remove [--json]
              Turns the schedule off and unloads + deletes the launchd job.
          macglanz-cli schedule status [--json]
              Shows the stored schedule and whether the launchd job is installed and loaded.
          macglanz-cli scan also stores each report and logs its id on stderr,
              so 'clean --report <id>' can reference it; add --strict to scan to
              turn warnings (e.g. missing Full Disk Access) into exit 1.

        """
    }

    private static let agent = """
        AI assistants (MCP, SPEC-016):
          macglanz-cli policy allow --rules safe --cap <size> [--label <text>]
              Pre-authorizes bounded automatic cleaning for an agent (e.g. --cap 10GB).
              Stored locally, revocable, audited; the engine's safety rules still apply.
          macglanz-cli policy list
              Lists agent policies (active/revoked, rules, cap).
          macglanz-cli policy revoke <policy-id>
              Revokes a policy; it approves nothing from then on.
          macglanz-cli cancel <GLZ-XXXX>
              Cancels a pending agent action and drops its plan.
          The agent itself runs through the separate 'macglanz-mcp' binary (stdio MCP server);
          connect it in your assistant's MCP settings. Read-only tools need no approval;
          cleaning needs your approval in the MacGlanz menu bar and its code, or a policy.

        """

    private static let footer = """
        Nothing is deleted: items go to the Trash and can be put back.
        Data goes to stdout, messages to stderr.
        Exit codes: 0 success, 1 error, 2 wrong command line.

        """
}
