// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// How risky a rule's targets are (REQ-RUL-02, REQ-RUL-06).
public enum SafetyLevel: String, Codable, Sendable, CaseIterable {
    case safe
    case caution
    /// Never part of one-click flows; needs an explicit per-rule opt-in.
    case neverAuto
}

/// A cleaning rule (SPEC-002 §5).
public protocol Rule: Sendable {
    var id: String { get }
    var summary: String { get }
    var safety: SafetyLevel { get }
    func matches(_ path: URL) -> Bool
}

/// A rule from `rules/*.json`: a glob applied to paths under one root folder.
public struct PathRule: Rule, Encodable, Hashable {
    public let id: String
    public let summary: String
    public let safety: SafetyLevel
    /// As written in the file, `~` allowed.
    public let rootPath: String
    public let pattern: String
    /// Bundle ids of apps whose running means their data is left alone by an automatic clean.
    public let skipWhileRunning: [String]?
    /// Process names that mean the same, for tools that are not apps (`xcodebuild`).
    public let skipWhileProcess: [String]?
    /// An automatic clean takes an item only when nothing in it changed for this many days.
    public let minAgeDays: Int?
    /// From a `rules.d` folder: an automatic clean only reports what such a rule finds (SPEC-019).
    public private(set) var isPlugin = false
    /// `rootPath` with `~` expanded.
    public let root: URL
    /// Name of the rule file without extension (`xcode`, `browsers`…); empty for rules built in code.
    public let source: String
    private let glob: Glob

    private enum CodingKeys: String, CodingKey {
        case id, summary, safety, rootPath, pattern, skipWhileRunning, skipWhileProcess, minAgeDays
    }

    /// Validates every field and throws `RuleError.invalidRule` on the first problem (REQ-RUL-04).
    public init(
        id: String,
        summary: String,
        safety: SafetyLevel,
        rootPath: String,
        pattern: String,
        source: String = "",
        skipWhileRunning: [String]? = nil,
        skipWhileProcess: [String]? = nil,
        minAgeDays: Int? = nil,
        homeDirectory: URL
    ) throws {
        try Self.validate(id: id, summary: summary, pattern: pattern)
        let expanded = PathMath.expandingTilde(rootPath, homeDirectory: homeDirectory)
        guard expanded.hasPrefix("/"), PathMath.normalized(expanded) != "/" else {
            throw RuleError.invalidRule(id: id, reason: "rootPath must be an absolute folder below / or start with ~")
        }
        let root = URL(filePath: expanded, directoryHint: .isDirectory).standardizedFileURL
        guard ProtectedPaths.canBeRuleRoot(root, homeDirectory: homeDirectory) else {
            throw RuleError.invalidRule(id: id, reason: "rootPath is a protected location")
        }
        self.id = id
        self.summary = summary
        self.safety = safety
        self.rootPath = rootPath
        self.pattern = pattern
        self.skipWhileRunning = skipWhileRunning
        self.skipWhileProcess = skipWhileProcess
        self.minAgeDays = minAgeDays
        self.root = root
        self.source = source
        self.glob = Glob(pattern)
    }

    /// The same rule, marked as one a rule file in `rules.d` brought.
    func asPlugin() -> PathRule {
        var rule = self
        rule.isPlugin = true
        return rule
    }

    /// True for paths strictly below `root` whose relative path matches the pattern.
    public func matches(_ path: URL) -> Bool {
        guard let relative = PathMath.relativePath(of: path, under: root) else { return false }
        return glob.matches(relative)
    }

    /// True when the pattern matches the folder and everything inside it, so the folder
    /// can be reported (and cleaned) as one item: pattern `**`, or `prefix/**` with
    /// `prefix` matching the folder.
    public func matchesSubtree(_ directory: URL) -> Bool {
        guard let relative = PathMath.relativePath(of: directory, under: root) else { return false }
        if pattern == "**" { return true }
        guard pattern.hasSuffix("/**") else { return false }
        return Glob(String(pattern.dropLast(3))).matches(relative)
    }

    private static func validate(id: String, summary: String, pattern: String) throws {
        let allowed = Set("abcdefghijklmnopqrstuvwxyz0123456789.-_")
        let parts = id.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count >= 2, parts.allSatisfy({ !$0.isEmpty }), id.allSatisfy(allowed.contains) else {
            throw RuleError.invalidRule(id: id, reason: "id must be lowercase and dot-namespaced, like xcode.derived-data")
        }
        guard !summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw RuleError.invalidRule(id: id, reason: "summary is empty")
        }
        let components = pattern.split(separator: "/", omittingEmptySubsequences: false)
        guard !pattern.isEmpty, !pattern.hasPrefix("/"), !components.contains("..") else {
            throw RuleError.invalidRule(id: id, reason: "pattern must be a relative glob without ..")
        }
    }
}
