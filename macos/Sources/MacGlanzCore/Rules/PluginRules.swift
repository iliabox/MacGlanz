// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// One loaded plugin rule file, shown in Settings → Rules and `macglanz-cli rules list`
/// (SPEC-019 REQ-RUL-11/14).
public struct PluginInfo: Codable, Sendable, Equatable {
    /// The `plugin.name` metadata, or the file name without extension when the file has none.
    public let name: String
    public let version: String
    public let author: String
    /// The plugin file's path.
    public let sourcePath: String
    /// How many of the file's rules were applied (the rest can be shadowed by a higher-priority source).
    public let ruleCount: Int

    public init(name: String, version: String, author: String, sourcePath: String, ruleCount: Int) {
        self.name = name
        self.version = version
        self.author = author
        self.sourcePath = sourcePath
        self.ruleCount = ruleCount
    }
}

/// The outcome of loading the bundled rules plus the plugin directories (SPEC-019).
public struct PluginLoadResult: Sendable {
    /// All rules in priority order: plugin directories first (highest priority first), bundled last.
    public let ruleSet: RuleSet
    /// Every loaded plugin file, in load order.
    public let plugins: [PluginInfo]
    /// Broken plugin files, reported by name; never partially applied (REQ-RUL-12).
    public let errors: [String]
    /// Unreadable plugin directories; loading continues with the rest (SPEC-019 §6).
    public let warnings: [String]
    /// Rule id → `"bundled"` or the plugin file path (REQ-RUL-14).
    public let origins: [String: String]
    /// How many rule files were loaded in total (bundled + plugin), for `rules validate`.
    public let filesLoaded: Int

    public init(
        ruleSet: RuleSet, plugins: [PluginInfo], errors: [String], warnings: [String],
        origins: [String: String], filesLoaded: Int
    ) {
        self.ruleSet = ruleSet
        self.plugins = plugins
        self.errors = errors
        self.warnings = warnings
        self.origins = origins
        self.filesLoaded = filesLoaded
    }

    /// Where a rule came from: `"bundled"` or the plugin file path (REQ-RUL-14).
    public func origin(of ruleID: String) -> String {
        origins[ruleID] ?? "bundled"
    }
}

/// Loads the bundled rules and merges the plugin rule directories (SPEC-019 REQ-RUL-10/12).
///
/// Plugin directories are given in priority order, highest first (admin, then user); bundled
/// rules are last, so a plugin rule wins on both id conflicts and match order. A rule id
/// already claimed by a higher-priority source is shadowed silently; a duplicate id inside
/// one directory is a per-file error. A broken file is reported by name and none of its rules
/// are applied. Symlinked rule files are refused (no escaping the rule-content sandbox).
/// A missing plugin directory is normal (no plugins installed); an unreadable one is a warning.
public enum PluginRuleLoader {
    public static func load(
        bundledDirectory: URL?,
        pluginDirectories: [URL],
        fileSystem: any FileSystemProviding,
        homeDirectory: URL,
        audit: (any AuditLogging)? = nil,
        clock: any Clock = SystemClock()
    ) -> PluginLoadResult {
        var state = LoadState()
        let context = LoadContext(fileSystem: fileSystem, homeDirectory: homeDirectory, audit: audit, clock: clock)
        for directory in pluginDirectories {
            loadPluginDirectory(directory, context: context, into: &state)
        }
        // Bundled rules come last: a plugin rule with the same id wins (REQ-RUL-10, §6).
        loadBundled(bundledDirectory, context: context, into: &state)
        return PluginLoadResult(
            ruleSet: RuleSet(rules: state.pluginRules + state.bundledRules),
            plugins: state.plugins, errors: state.errors, warnings: state.warnings,
            origins: state.origins, filesLoaded: state.plugins.count + state.bundledFileCount
        )
    }

    /// The immutable inputs threaded through the load helpers.
    private struct LoadContext: Sendable {
        let fileSystem: any FileSystemProviding
        let homeDirectory: URL
        let audit: (any AuditLogging)?
        let clock: any Clock
    }

    /// Mutable state threaded through the load helpers.
    private struct LoadState {
        var pluginRules: [PathRule] = []
        var bundledRules: [PathRule] = []
        var plugins: [PluginInfo] = []
        var errors: [String] = []
        var warnings: [String] = []
        var origins: [String: String] = [:]
        var claimed: Set<String> = []
        var bundledFileCount = 0
    }

    private static func loadPluginDirectory(
        _ directory: URL, context: LoadContext, into state: inout LoadState
    ) {
        let files: [URL]
        do {
            files = try context.fileSystem.contentsOfDirectory(at: directory)
                .filter { $0.pathExtension == "json" }
                .sorted { $0.lastPathComponent < $1.lastPathComponent }
        } catch {
            if case MacGlanzError.notFound = error { return }
            state.warnings.append("\(directory.path): \(String(describing: error))")
            return
        }
        var claimedInDirectory: Set<String> = []
        for file in files {
            loadPluginFile(file, claimedInDirectory: &claimedInDirectory, context: context, into: &state)
        }
    }

    private static func loadPluginFile(
        _ file: URL, claimedInDirectory: inout Set<String>, context: LoadContext, into state: inout LoadState
    ) {
        let name = file.lastPathComponent
        let loaded: ParsedRuleFile
        do {
            let attributes = try context.fileSystem.attributes(of: file)
            guard attributes.kind != .symbolicLink else {
                throw RuleError.invalidFile(source: name, reason: "symlinked rule files are refused")
            }
            loaded = try RuleSet.parse(
                json: try context.fileSystem.data(contentsOf: file),
                source: file.deletingPathExtension().lastPathComponent,
                homeDirectory: context.homeDirectory
            )
            if let duplicate = loaded.rules.first(where: { claimedInDirectory.contains($0.id) }) {
                throw RuleError.duplicateID(duplicate.id)
            }
        } catch {
            state.errors.append("\(file.path): \(String(describing: error))")
            return
        }
        let accepted = loaded.rules.filter { !state.claimed.contains($0.id) }
        claimedInDirectory.formUnion(loaded.rules.map(\.id))
        state.claimed.formUnion(loaded.rules.map(\.id))
        for rule in accepted {
            state.origins[rule.id] = file.path
        }
        state.pluginRules.append(contentsOf: accepted.map { $0.asPlugin() })
        let metadata = loaded.plugin
        state.plugins.append(PluginInfo(
            name: metadata?.name ?? file.deletingPathExtension().lastPathComponent,
            version: metadata?.version ?? "",
            author: metadata?.author ?? "",
            sourcePath: file.path,
            ruleCount: accepted.count
        ))
        context.audit?.append(AuditEvent(
            time: context.clock.now(), type: .ruleLoaded, actor: .user,
            details: ["file": file.path, "count": "\(accepted.count)"]
        ))
    }

    private static func loadBundled(_ bundledDirectory: URL?, context: LoadContext, into state: inout LoadState) {
        guard let bundledDirectory else { return }
        do {
            let bundled = try RuleSet.load(
                directory: bundledDirectory, fileSystem: context.fileSystem, homeDirectory: context.homeDirectory
            )
            state.bundledFileCount = (try? context.fileSystem.contentsOfDirectory(at: bundledDirectory))
                .map { $0.filter { $0.pathExtension == "json" }.count } ?? 0
            for rule in bundled.all where !state.claimed.contains(rule.id) {
                state.bundledRules.append(rule)
                state.origins[rule.id] = "bundled"
            }
        } catch {
            state.errors.append("bundled: \(String(describing: error))")
        }
    }
}
