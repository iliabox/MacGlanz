// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// An ordered list of rules. Order matters: the first matching rule wins (REQ-RUL-05).
public struct RuleSet: Sendable {
    public let all: [PathRule]

    public init(rules: [PathRule]) {
        self.all = rules
    }

    /// Decodes `{"rules": [...]}` or a bare array (REQ-RUL-01). Throws on bad JSON,
    /// bad fields or duplicate ids (REQ-RUL-04).
    public init(json data: Data, source: String = "", homeDirectory: URL) throws {
        self.all = try Self.parse(json: data, source: source, homeDirectory: homeDirectory).rules
    }

    /// Parses one rule file into its rules and the optional `plugin` metadata block
    /// (SPEC-019 REQ-RUL-11). Throws on bad JSON, bad fields or duplicate ids (REQ-RUL-04).
    public static func parse(json data: Data, source: String = "", homeDirectory: URL) throws -> ParsedRuleFile {
        let raw = try Self.decode(data, source: source)
        let rules = try raw.rules.map { try $0.rule(source: source, homeDirectory: homeDirectory) }
        try Self.checkUniqueIDs(rules)
        return ParsedRuleFile(rules: rules, plugin: raw.plugin)
    }

    /// Loads every `*.json` in a folder, in file-name order, through the given file system.
    public static func load(directory: URL, fileSystem: any DirectoryListing & FileDataReading, homeDirectory: URL) throws -> RuleSet {
        let files = try fileSystem.contentsOfDirectory(at: directory)
            .filter { $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        var rules: [PathRule] = []
        for file in files {
            let source = file.deletingPathExtension().lastPathComponent
            rules += try RuleSet(json: fileSystem.data(contentsOf: file), source: source, homeDirectory: homeDirectory).all
        }
        try checkUniqueIDs(rules)
        return RuleSet(rules: rules)
    }

    /// The first rule matching the path, or nil.
    public func rule(for path: URL) -> PathRule? {
        all.first { $0.matches(path) }
    }

    /// The first rule that matches the whole folder (see `PathRule.matchesSubtree`).
    public func subtreeOwner(of directory: URL) -> PathRule? {
        all.first { $0.matchesSubtree(directory) }
    }

    /// Rules for one-click flows: `neverAuto` rules only when opted in (REQ-RUL-06).
    public func smartScanRules(optedIn: Set<String> = []) -> RuleSet {
        RuleSet(rules: all.filter { $0.safety != .neverAuto || optedIn.contains($0.id) })
    }

    /// Rule id prefix of the built-in temporary-files areas (SPEC-021); never auto-cleaned.
    public static let tmpRuleIDPrefix = "tmp."

    /// A temporary file changed within this many seconds is in use as far as cleaning goes (SPEC-021
    /// REQ-TMP-03); the scan and the Cleaner both apply it (SPEC-022 REQ-SEC-04).
    public static let tmpRecentInterval: TimeInterval = 3600

    /// The temporary-files rules (SPEC-021), e.g. for the dedicated tmp scanner.
    public func tmpRules() -> RuleSet {
        RuleSet(rules: all.filter { $0.id.hasPrefix(Self.tmpRuleIDPrefix) })
    }

    /// The rule set without the temporary-files rules, so the ordinary junk scan does not
    /// double-report them (SPEC-021): `TmpScanner` scans those roots itself, file by file.
    public func excludingTmpRules() -> RuleSet {
        RuleSet(rules: all.filter { !$0.id.hasPrefix(Self.tmpRuleIDPrefix) })
    }

    private static func checkUniqueIDs(_ rules: [PathRule]) throws {
        var seen: Set<String> = []
        for rule in rules where !seen.insert(rule.id).inserted {
            throw RuleError.duplicateID(rule.id)
        }
    }

    private static func decode(_ data: Data, source: String) throws -> (rules: [RawRule], plugin: PluginMetadata?) {
        let whitespace: Set<UInt8> = [0x20, 0x09, 0x0A, 0x0D]
        let decoder = JSONDecoder()
        do {
            if data.first(where: { !whitespace.contains($0) }) == UInt8(ascii: "[") {
                return (try decoder.decode([RawRule].self, from: data), nil)
            }
            let file = try decoder.decode(RuleFile.self, from: data)
            return (file.rules, file.plugin)
        } catch {
            throw RuleError.invalidFile(source: source, reason: String(describing: error))
        }
    }
}

/// One parsed rule file: its rules plus the optional `plugin` metadata (SPEC-019 REQ-RUL-11).
public struct ParsedRuleFile: Sendable {
    public let rules: [PathRule]
    public let plugin: PluginMetadata?

    public init(rules: [PathRule], plugin: PluginMetadata?) {
        self.rules = rules
        self.plugin = plugin
    }
}

/// The optional `plugin: { name, version, author }` block of a rule file (SPEC-019 §4).
public struct PluginMetadata: Codable, Sendable, Equatable {
    public let name: String
    public let version: String
    public let author: String

    public init(name: String, version: String, author: String) {
        self.name = name
        self.version = version
        self.author = author
    }
}

private struct RuleFile: Decodable {
    let rules: [RawRule]
    let plugin: PluginMetadata?
}

private struct RawRule: Decodable {
    let id: String
    let summary: String
    let safety: SafetyLevel
    let rootPath: String
    let pattern: String
    let skipWhileRunning: [String]?
    let skipWhileProcess: [String]?
    let minAgeDays: Int?

    func rule(source: String, homeDirectory: URL) throws -> PathRule {
        try PathRule(
            id: id, summary: summary, safety: safety, rootPath: rootPath, pattern: pattern,
            source: source, skipWhileRunning: skipWhileRunning, skipWhileProcess: skipWhileProcess,
            minAgeDays: minAgeDays, homeDirectory: homeDirectory
        )
    }
}
