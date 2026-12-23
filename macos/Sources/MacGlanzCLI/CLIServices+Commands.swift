// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// What each command takes from the services (SPEC-024 REQ-SOL-05).

extension AuditCommand.Dependencies {
    init(_ services: CLIServices) {
        self.init(
            console: services.console, clock: services.cleaning.clock, loadRules: services.rules.loadRules,
            auditLog: services.auditExport.auditLog, reportRenderer: services.auditExport.reportRenderer,
            writeFile: services.files.writeFile, appVersion: services.auditExport.appVersion
        )
    }
}

extension CancelCommand.Dependencies {
    init(_ services: CLIServices) {
        self.init(
            console: services.console, audit: services.agents.audit, approvals: services.agents.approvals,
            clock: services.cleaning.clock
        )
    }
}

extension CleanCommand.Dependencies {
    init(_ services: CLIServices) {
        self.init(
            cleaner: services.cleaning.cleaner, console: services.console, readFile: services.files.readFile,
            reportStore: services.cleaning.reportStore, restrictions: services.cleaning.restrictions,
            homeDirectory: services.files.homeDirectory, currentDirectory: services.files.currentDirectory
        )
    }
}

extension ConfigCommand.Dependencies {
    init(_ services: CLIServices) {
        self.init(
            console: services.console, readFile: services.files.readFile,
            preferences: services.automation.preferences, managedConfig: services.automation.managedConfig
        )
    }
}

extension DuplicatesCommand.Dependencies {
    init(_ services: CLIServices) {
        self.init(
            console: services.console, duplicateFinder: services.mac.duplicateFinder,
            homeDirectory: services.files.homeDirectory
        )
    }
}

extension HealthCommand.Dependencies {
    init(_ services: CLIServices) {
        self.init(
            console: services.console, health: services.mac.health
        )
    }
}

extension HistoryCommand.Dependencies {
    init(_ services: CLIServices) {
        self.init(
            history: services.cleaning.history, console: services.console
        )
    }
}

extension PolicyCommand.Dependencies {
    init(_ services: CLIServices) {
        self.init(
            console: services.console, audit: services.agents.audit, policies: services.agents.policies,
            clock: services.cleaning.clock
        )
    }
}

extension RulesCommand.Dependencies {
    init(_ services: CLIServices) {
        self.init(
            console: services.console, loadRules: services.rules.loadRules, ruleFiles: services.rules.ruleFiles,
            loadRulesWithPlugins: services.rules.loadRulesWithPlugins,
            homeDirectory: services.files.homeDirectory
        )
    }
}

extension ScanCommand.Dependencies {
    init(_ services: CLIServices) {
        self.init(
            modules: services.cleaning.modules, console: services.console,
            reportStore: services.cleaning.reportStore
        )
    }
}

extension ScheduleCommand.Dependencies {
    init(_ services: CLIServices) {
        self.init(
            console: services.console, audit: services.agents.audit, clock: services.cleaning.clock,
            preferences: services.automation.preferences, managedConfig: services.automation.managedConfig,
            launchdJobs: services.automation.launchdJobs, programPath: services.automation.programPath
        )
    }
}

extension UndoCommand.Dependencies {
    init(_ services: CLIServices) {
        self.init(
            cleaner: services.cleaning.cleaner, history: services.cleaning.history, console: services.console
        )
    }
}

extension UninstallCommand.Dependencies {
    init(_ services: CLIServices) {
        self.init(
            cleaner: services.cleaning.cleaner, console: services.console, appIndex: services.mac.appIndex,
            leftoverLocator: services.mac.leftoverLocator, runningApps: services.mac.runningApps,
            restrictions: services.cleaning.restrictions
        )
    }
}
