// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// Everything the commands work with, by topic; each command takes only its own part of it.
public struct CLIServices: Sendable {
    public let console: any Console
    public let cleaning: CleaningServices
    public let agents: AgentServices
    public let mac: MacServices
    public let rules: RuleServices
    public let auditExport: AuditExportServices
    public let automation: AutomationServices
    public let files: FileServices

    public init(
        console: any Console, cleaning: CleaningServices, agents: AgentServices, mac: MacServices,
        rules: RuleServices, auditExport: AuditExportServices, automation: AutomationServices, files: FileServices
    ) {
        self.console = console
        self.cleaning = cleaning
        self.agents = agents
        self.mac = mac
        self.rules = rules
        self.auditExport = auditExport
        self.automation = automation
        self.files = files
    }
}

/// Finding, cleaning and putting back.
public struct CleaningServices: Sendable {
    public let modules: any ScanModuleProviding
    public let cleaner: any Cleaning
    public let history: any HistoryReading
    /// Stored scan reports, so `clean --report <id>` works (SPEC-011 §10).
    public let reportStore: (any ReportStore)?
    /// What the managed config allows a clean to do (SPEC-022 REQ-SEC-07).
    public let restrictions: CleanRestrictions
    public let clock: any Clock

    public init(
        modules: any ScanModuleProviding,
        cleaner: any Cleaning,
        history: any HistoryReading,
        reportStore: (any ReportStore)? = nil,
        restrictions: CleanRestrictions,
        clock: any Clock = SystemClock()
    ) {
        self.modules = modules
        self.cleaner = cleaner
        self.history = history
        self.reportStore = reportStore
        self.restrictions = restrictions
        self.clock = clock
    }
}

/// What an AI assistant may do, and the record of it.
public struct AgentServices: Sendable {
    /// The audit log (SPEC-014): policy and approval changes are recorded there.
    public let audit: any AuditLogging
    /// Agent policies (SPEC-016 REQ-MCP-13) and the approval channel (SPEC-016 §5).
    public let policies: any AgentPolicyStoring
    public let approvals: any AgentApprovalBridging

    public init(
        audit: any AuditLogging,
        policies: any AgentPolicyStoring,
        approvals: any AgentApprovalBridging
    ) {
        self.audit = audit
        self.policies = policies
        self.approvals = approvals
    }
}

/// What is read from this Mac.
public struct MacServices: Sendable {
    /// The duplicate finder (SPEC-006) for `duplicates`; nil when not wired.
    public let duplicateFinder: (any DuplicateFinding)?
    /// Installed apps (SPEC-007) and their leftovers, for `uninstall`.
    public let appIndex: (any AppIndexing)?
    public let leftoverLocator: (any LeftoverLocating)?
    /// Which apps are running: `uninstall` refuses them, and refuses everything when this is not wired.
    public let runningApps: (any RunningAppControlling)?
    /// The health check (SPEC-008) for `health`.
    public let health: (any HealthChecking)?

    public init(
        duplicateFinder: (any DuplicateFinding)? = nil,
        appIndex: (any AppIndexing)? = nil,
        leftoverLocator: (any LeftoverLocating)? = nil,
        runningApps: (any RunningAppControlling)? = nil,
        health: (any HealthChecking)? = nil
    ) {
        self.duplicateFinder = duplicateFinder
        self.appIndex = appIndex
        self.leftoverLocator = leftoverLocator
        self.runningApps = runningApps
        self.health = health
    }
}

/// The cleaning rules, bundled and plugin.
public struct RuleServices: Sendable {
    /// The bundled rules, for `rules list` and the audit fingerprint.
    public let loadRules: (@Sendable () throws -> RuleSet)?
    /// The rule files as (name, JSON) pairs, for `rules validate`.
    public let ruleFiles: (@Sendable () throws -> [(name: String, data: Data)])?
    /// Bundled + plugin rules with their origins and per-file errors, for `rules list|validate`
    /// (SPEC-019 REQ-RUL-14); nil when not wired.
    public let loadRulesWithPlugins: (@Sendable () throws -> PluginLoadResult)?
    /// The plugin rule files, for `rules validate` (SPEC-019); nil when not wired.
    public let pluginRuleFiles: (@Sendable () throws -> [PluginRuleFile])?

    public init(
        loadRules: (@Sendable () throws -> RuleSet)? = nil,
        ruleFiles: (@Sendable () throws -> [(name: String, data: Data)])? = nil,
        loadRulesWithPlugins: (@Sendable () throws -> PluginLoadResult)? = nil,
        pluginRuleFiles: (@Sendable () throws -> [PluginRuleFile])? = nil
    ) {
        self.loadRules = loadRules
        self.ruleFiles = ruleFiles
        self.loadRulesWithPlugins = loadRulesWithPlugins
        self.pluginRuleFiles = pluginRuleFiles
    }
}

/// The audit report.
public struct AuditExportServices: Sendable {
    /// The audit log read back, for `audit export` (SPEC-014 REQ-AUD-05); nil when not wired.
    public let auditLog: (any AuditLogStore)?
    /// Renders the audit report as PDF, for `audit export --pdf`; nil when not wired.
    public let reportRenderer: (any AuditReportRendering)?
    /// The app's version, printed into the audit report.
    public let appVersion: String

    public init(
        auditLog: (any AuditLogStore)? = nil,
        reportRenderer: (any AuditReportRendering)? = nil,
        appVersion: String = AppConstants.version
    ) {
        self.auditLog = auditLog
        self.reportRenderer = reportRenderer
        self.appVersion = appVersion
    }
}

/// The schedule and who manages it.
public struct AutomationServices: Sendable {
    /// The stored schedule, for `schedule set/remove` (SPEC-013); nil when not wired.
    public let preferences: (any PreferencesStore)?
    /// The managed config (SPEC-020): nil when not wired. In production `preferences` is the
    /// `ManagedPreferencesStore` decorator over this reader.
    public let managedConfig: (any ManagedConfigReading)?
    /// Installs/removes the per-user launchd job (SPEC-013 REQ-AUT-02); nil in the MAS build.
    public let launchdJobs: (any LaunchdJobManaging)?
    /// This executable's path, used as the launchd job's program.
    public let programPath: String

    public init(
        preferences: (any PreferencesStore)? = nil,
        managedConfig: (any ManagedConfigReading)? = nil,
        launchdJobs: (any LaunchdJobManaging)? = nil,
        programPath: String = "/usr/local/bin/macglanz-cli"
    ) {
        self.preferences = preferences
        self.managedConfig = managedConfig
        self.launchdJobs = launchdJobs
        self.programPath = programPath
    }
}

/// Files and folders the commands name.
public struct FileServices: Sendable {
    public let readFile: @Sendable (URL) throws -> Data
    /// Writes bytes to a file, for `audit export --output`; nil when not wired.
    public let writeFile: (@Sendable (Data, URL) throws -> Void)?
    public let homeDirectory: URL
    /// Relative paths (e.g. `clean --report r.json`) start here, like a shell's.
    public let currentDirectory: URL

    public init(
        readFile: @escaping @Sendable (URL) throws -> Data,
        writeFile: (@Sendable (Data, URL) throws -> Void)? = nil,
        homeDirectory: URL = URL(filePath: "/"),
        currentDirectory: URL = URL(filePath: "/")
    ) {
        self.readFile = readFile
        self.writeFile = writeFile
        self.homeDirectory = homeDirectory
        self.currentDirectory = currentDirectory
    }
}
