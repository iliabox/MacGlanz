// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzClean
import MacGlanzCore
import MacGlanzMCP
import MacGlanzScan
import MacGlanzSystem

/// The `macglanz-mcp` composition root (SPEC-016 §6): the same engines, stores and rules as the app
/// and the CLI — zero duplicated logic. stdio only: no network listener, no credentials (REQ-MCP-02).
func makeServices() -> MCPServices {
    let fileSystem = FileManagerFileSystem()
    let store = FileManagerFileStore()
    let home = FileManager.default.homeDirectoryForCurrentUser
    let index = DiskIndex(fileSystem: fileSystem)
    DiskIndex.removeObsoleteCache(store: store)
    // SPEC-020: an agent must not touch what the admin excluded. stdout belongs to the protocol.
    let managedReader = FileManagedConfigReader(store: store)
    let managed = managedReader.managedConfig()
    if let warning = managedReader.lastWarning {
        FileHandle.standardError.write(Data("macglanz-mcp: warning: \(warning)\n".utf8))
    }
    let ignore = FileIgnoreListStore.withManagedPaths(managed, store: store, homeDirectory: home)
    let history = FileHistoryStore(fileURL: FileHistoryStore.defaultLocation(), store: store)
    let audit = FileAuditLog(fileURL: FileAuditLog.defaultLocation(), store: store)
    let cleaner = Cleaner(
        trash: FileManagerTrashService(store: store, homeDirectory: home), history: history, fileSystem: fileSystem,
        ignore: ignore, homeDirectory: home, audit: audit,
        restrictions: CleanRestrictions(managed: managed),
        openFiles: LsofOpenFileChecker(runner: FoundationProcessRunner())
    )
    let catalog = ScanModuleCatalog(
        fileSystem: fileSystem, ignore: ignore, homeDirectory: home,
        workerLimit: ScanEngine.defaultWorkerLimit(cores: ProcessInfo.processInfo.activeProcessorCount),
        diskIndex: index, audit: audit,
        openFiles: LsofOpenFileChecker(runner: FoundationProcessRunner())
    )
    return MCPServices(
        modules: catalog,
        cleaner: cleaner,
        history: history,
        audit: audit,
        policies: FileAgentPolicyStore(fileURL: FileAgentPolicyStore.defaultLocation(), store: store),
        approvals: FileAgentApprovalBridge.default(store: store),
        // The same rules as the scans, or a policy would judge an item by another rule's safety (SPEC-019).
        rules: { AppRules.loadAll(fileSystem: fileSystem, homeDirectory: home).ruleSet.smartScanRules() },
        health: HealthChecker(readings: SystemReadings()),
        duplicates: DuplicateFinder(
            fileSystem: fileSystem, hasher: SHA256Hasher(fileSystem: fileSystem), roots: [home],
            excluding: [home.appending(component: "Library", directoryHint: .isDirectory)],
            ignore: ignore, homeDirectory: home, minSize: DuplicateFinder.appMinimumSize
        ),
        apps: AppIndex(
            fileSystem: fileSystem, metadata: BundleMetadataReader(fileSystem: fileSystem, lastUsed: SpotlightLastUsed()), diskIndex: index,
            roots: [
                URL(filePath: "/Applications", directoryHint: .isDirectory),
                home.appending(component: "Applications", directoryHint: .isDirectory)
            ]
        ),
        leftovers: LeftoverLocator(fileSystem: fileSystem, diskIndex: index, homeDirectory: home),
        homeDirectory: home,
        restrictions: CleanRestrictions(managed: managed),
        diskIndex: index
    )
}

let server = MCPServer(services: makeServices())
try await server.loop(transport: StdioMCPTransport())
