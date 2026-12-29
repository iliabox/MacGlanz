// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzClean
import MacGlanzCLI
import MacGlanzCore
import MacGlanzRuntime
import MacGlanzScan
import MacGlanzSystem

/// stdout for data, stderr for everything else; questions only when stdin is a terminal (REQ-CLI-07/08).
struct TerminalConsole: Console {
    func write(_ text: String) {
        FileHandle.standardOutput.write(Data(text.utf8))
    }

    func log(_ text: String) {
        FileHandle.standardError.write(Data(text.utf8))
    }

    func ask(_ question: String) -> String? {
        guard isatty(STDIN_FILENO) == 1 else { return nil }
        log(question)
        return readLine() ?? ""
    }
}

/// The launchd job manager for the direct build; nil in the MAS build (sandbox forbids launchd).
func launchdJobs(store: FileManagerFileStore, home: URL) -> (any LaunchdJobManaging)? {
    #if MAS
    return nil
    #else
    return LaunchdJobManager(
        store: store, controller: LaunchctlController(),
        agentsDirectory: LaunchdJobManager.defaultAgentsDirectory(home: home)
    )
    #endif
}

/// The rule loaders for `rules list|validate` (SPEC-011 REQ-CLI-06, SPEC-019 REQ-RUL-14):
/// the bundled rules merged with the plugin rules.d directories.
struct RuleSources {
    let loadRules: @Sendable () throws -> RuleSet
    let ruleFiles: @Sendable () throws -> [(name: String, data: Data)]
    let loadRulesWithPlugins: @Sendable () throws -> PluginLoadResult
    let pluginRuleFiles: @Sendable () throws -> [PluginRuleFile]
}

func makeRuleSources(fileSystem: FileManagerFileSystem, audit: FileAuditLog, home: URL) -> RuleSources {
    RuleSources(
        loadRules: { AppRules.loadAll(fileSystem: fileSystem, homeDirectory: home, audit: audit).ruleSet },
        ruleFiles: {
            guard let directory = BundledRules.directory,
                  let names = try? fileSystem.contentsOfDirectory(at: directory).filter({ $0.pathExtension == "json" })
            else { return [] }
            return try names.map { name in (name.lastPathComponent, try fileSystem.data(contentsOf: name)) }
        },
        loadRulesWithPlugins: { AppRules.loadAll(fileSystem: fileSystem, homeDirectory: home, audit: audit) },
        pluginRuleFiles: {
            var files: [PluginRuleFile] = []
            for directory in AppRules.pluginDirectories(homeDirectory: home) {
                guard let names = try? fileSystem.contentsOfDirectory(at: directory)
                    .filter({ $0.pathExtension == "json" })
                    .sorted(by: { $0.lastPathComponent < $1.lastPathComponent })
                else { continue }
                for name in names {
                    files.append(PluginRuleFile(name: name.lastPathComponent, path: name.path, data: try fileSystem.data(contentsOf: name)))
                }
            }
            return files
        }
    )
}

/// The `macglanz-cli` composition root (SPEC-011): the same `Engine` as the app and the MCP server,
/// plus what only the command line needs.
func makeTool() -> CommandLineTool {
    let home = FileManager.default.homeDirectoryForCurrentUser
    let engine = Engine(environment: RuntimeEnvironment(homeDirectory: home))
    if let warning = engine.managedWarning {
        FileHandle.standardError.write(Data("macglanz-cli: warning: \(warning)\n".utf8))
    }
    let reports = FileReportStore(folderURL: FileReportStore.defaultLocation(), store: engine.store)
    let rules = makeRuleSources(fileSystem: engine.fileSystem, audit: engine.audit, home: home)
    return CommandLineTool(services: CLIServices(
        console: TerminalConsole(),
        cleaning: .init(
            modules: engine.catalog,
            cleaner: engine.cleaner,
            history: engine.history,
            reportStore: reports,
            restrictions: engine.restrictions
        ),
        agents: .init(
            audit: engine.audit,
            policies: engine.policies,
            approvals: engine.approvals
        ),
        mac: .init(
            duplicateFinder: engine.duplicateFinder,
            appIndex: engine.appIndex,
            leftoverLocator: engine.leftoverLocator,
            runningApps: WorkspaceRunningApps(),
            health: HealthChecker(readings: SystemReadings())
        ),
        rules: .init(
            loadRules: rules.loadRules,
            ruleFiles: rules.ruleFiles,
            loadRulesWithPlugins: rules.loadRulesWithPlugins,
            pluginRuleFiles: rules.pluginRuleFiles
        ),
        auditExport: .init(
            auditLog: engine.audit,
            reportRenderer: PDFKitAuditReportRenderer(),
            appVersion: (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? AppConstants.version
        ),
        automation: .init(
            preferences: ManagedPreferencesStore(
                base: DefaultsPreferencesStore.shared(defaults: engine.preferenceDefaults), managed: engine.managed
            ),
            managedConfig: engine.managedReader,
            // The MAS build cannot use launchd (sandbox): no job manager is wired there.
            launchdJobs: launchdJobs(store: engine.store, home: home),
            // The full path: launchd knows neither the shell's PATH nor its current folder. A symbolic link
            // stays one, so a job keeps working after an update replaces what it points to.
            programPath: (Bundle.main.executableURL?.standardizedFileURL.path(percentEncoded: false)) ?? "/usr/local/bin/macglanz-cli"
        ),
        files: .init(
            readFile: { try Data(contentsOf: $0) },
            writeFile: { try $0.write(to: $1) },
            homeDirectory: home,
            currentDirectory: URL(filePath: FileManager.default.currentDirectoryPath, directoryHint: .isDirectory)
        )
    ))
}

let currentDirectory = URL(filePath: FileManager.default.currentDirectoryPath, directoryHint: .isDirectory)
let homeDirectory = FileManager.default.homeDirectoryForCurrentUser
let code = await makeTool().run(Array(CommandLine.arguments.dropFirst()), currentDirectory: currentDirectory, homeDirectory: homeDirectory)
exit(code.rawValue)
