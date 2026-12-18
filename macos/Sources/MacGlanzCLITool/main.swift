// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzClean
import MacGlanzCLI
import MacGlanzCore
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

/// The one scan-module catalog every CLI command shares (SPEC-011 REQ-CLI-02), with the
/// SPEC-021 in-use checker wired in.
func makeCatalog(
    fileSystem: any FileSystemProviding, ignore: any IgnoreListProviding, home: URL,
    index: any DiskIndexing, audit: any AuditLogging
) -> ScanModuleCatalog {
    ScanModuleCatalog(
        fileSystem: fileSystem, ignore: ignore,
        homeDirectory: home, workerLimit: ScanEngine.defaultWorkerLimit(cores: ProcessInfo.processInfo.activeProcessorCount),
        diskIndex: index, audit: audit,
        openFiles: LsofOpenFileChecker(runner: FoundationProcessRunner())
    )
}

/// The `macglanz-cli` composition root (SPEC-011): the app's services, its history and ignore list.
func makeTool() -> CommandLineTool {
    let fileSystem = FileManagerFileSystem()
    let store = FileManagerFileStore()
    // SPEC-020: the managed config (admin-writable, strictly validated, never written here)
    // overlays the user defaults; its ignorePaths are read-only additions to the ignore list.
    let managedReader = FileManagedConfigReader(store: store)
    let managed = managedReader.managedConfig()
    if let warning = managedReader.lastWarning {
        FileHandle.standardError.write(Data("macglanz-cli: warning: \(warning)\n".utf8))
    }
    let home = FileManager.default.homeDirectoryForCurrentUser
    let ignore = FileIgnoreListStore.withManagedPaths(managed, store: store, homeDirectory: home)
    let history = FileHistoryStore(fileURL: FileHistoryStore.defaultLocation(), store: store)
    let audit = FileAuditLog(fileURL: FileAuditLog.defaultLocation(), store: store)
    let index = DiskIndex(fileSystem: fileSystem)
    DiskIndex.removeObsoleteCache(store: store)
    let cleaner = Cleaner(
        trash: FileManagerTrashService(store: store, homeDirectory: home), history: history, fileSystem: fileSystem,
        ignore: ignore, homeDirectory: home, audit: audit,
        restrictions: CleanRestrictions(managed: managed),
        openFiles: LsofOpenFileChecker(runner: FoundationProcessRunner())
    )
    let reports = FileReportStore(folderURL: FileReportStore.defaultLocation(), store: store)
    let rules = makeRuleSources(fileSystem: fileSystem, audit: audit, home: home)
    return CommandLineTool(services: CLIServices(
        modules: makeCatalog(fileSystem: fileSystem, ignore: ignore, home: home, index: index, audit: audit),
        cleaner: cleaner, history: history, console: TerminalConsole(),
        readFile: { try Data(contentsOf: $0) },
        audit: audit,
        policies: FileAgentPolicyStore(fileURL: FileAgentPolicyStore.defaultLocation(), store: store),
        approvals: FileAgentApprovalBridge.default(store: store),
        duplicateFinder: DuplicateFinder(
            fileSystem: fileSystem, hasher: SHA256Hasher(fileSystem: fileSystem), roots: [home],
            excluding: [home.appending(component: "Library", directoryHint: .isDirectory)],
            ignore: ignore, homeDirectory: home, minSize: DuplicateFinder.appMinimumSize
        ),
        appIndex: AppIndex(
            fileSystem: fileSystem,
            metadata: BundleMetadataReader(fileSystem: fileSystem, lastUsed: SpotlightLastUsed()),
            diskIndex: index,
            roots: [URL(filePath: "/Applications", directoryHint: .isDirectory),
                    home.appending(component: "Applications", directoryHint: .isDirectory)]
        ),
        leftoverLocator: LeftoverLocator(fileSystem: fileSystem, diskIndex: index, homeDirectory: home),
        runningApps: WorkspaceRunningApps(),
        health: HealthChecker(readings: SystemReadings()),
        reportStore: reports,
        loadRules: rules.loadRules,
        ruleFiles: rules.ruleFiles,
        loadRulesWithPlugins: rules.loadRulesWithPlugins,
        pluginRuleFiles: rules.pluginRuleFiles,
        auditLog: audit,
        reportRenderer: PDFKitAuditReportRenderer(),
        writeFile: { try $0.write(to: $1) },
        appVersion: (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? AppConstants.version,
        preferences: ManagedPreferencesStore(base: DefaultsPreferencesStore.shared(), managed: managed),
        managedConfig: managedReader,
        restrictions: CleanRestrictions(managed: managed),
        // The MAS build cannot use launchd (sandbox): no job manager is wired there.
        launchdJobs: launchdJobs(store: store, home: home),
        // The full path: launchd knows neither the shell's PATH nor its current folder. A symbolic link
        // stays one, so a job keeps working after an update replaces what it points to.
        programPath: (Bundle.main.executableURL?.standardizedFileURL.path(percentEncoded: false)) ?? "/usr/local/bin/macglanz-cli",
        homeDirectory: home,
        currentDirectory: URL(filePath: FileManager.default.currentDirectoryPath, directoryHint: .isDirectory)
    ))
}

let currentDirectory = URL(filePath: FileManager.default.currentDirectoryPath, directoryHint: .isDirectory)
let homeDirectory = FileManager.default.homeDirectoryForCurrentUser
let code = await makeTool().run(Array(CommandLine.arguments.dropFirst()), currentDirectory: currentDirectory, homeDirectory: homeDirectory)
exit(code.rawValue)
