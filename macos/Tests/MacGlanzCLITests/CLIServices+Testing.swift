// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

import MacGlanzCLI

/// Lets a test name only the parts its command needs.
extension CLIServices {
    init(
        modules: any ScanModuleProviding,
        cleaner: any Cleaning,
        history: any HistoryStore,
        console: any Console,
        readFile: @escaping @Sendable (URL) throws -> Data,
        audit: any AuditLogging,
        policies: any AgentPolicyStoring,
        approvals: any AgentApprovalBridging,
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
        restrictions: CleanRestrictions,
        launchdJobs: (any LaunchdJobManaging)? = nil,
        programPath: String = "/usr/local/bin/macglanz-cli",
        homeDirectory: URL = URL(filePath: "/"),
        currentDirectory: URL = URL(filePath: "/")
    ) {
        self.init(
            console: console,
            cleaning: .init(
                modules: modules, cleaner: cleaner, history: history, reportStore: reportStore, restrictions: restrictions, clock: clock
            ),
            agents: .init(audit: audit, policies: policies, approvals: approvals),
            mac: .init(
                duplicateFinder: duplicateFinder, appIndex: appIndex, leftoverLocator: leftoverLocator,
                runningApps: runningApps, health: health
            ),
            rules: .init(
                loadRules: loadRules, ruleFiles: ruleFiles, loadRulesWithPlugins: loadRulesWithPlugins, pluginRuleFiles: pluginRuleFiles
            ),
            auditExport: .init(auditLog: auditLog, reportRenderer: reportRenderer, appVersion: appVersion),
            automation: .init(preferences: preferences, managedConfig: managedConfig, launchdJobs: launchdJobs, programPath: programPath),
            files: .init(readFile: readFile, writeFile: writeFile, homeDirectory: homeDirectory, currentDirectory: currentDirectory)
        )
    }
}
