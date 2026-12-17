// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Paths, rule ids and categories the user never wants touched (REQ-SAF-03).
/// Every scanner and the Cleaner check it.
public struct IgnoreList: Codable, Sendable, Equatable {
    public static let currentVersion = 1

    public let version: Int
    /// Absolute paths; everything at or below them is ignored.
    public let paths: [String]
    public let ruleIDs: Set<String>
    public let categories: Set<ScanCategory>

    public init(paths: [URL] = [], ruleIDs: Set<String> = [], categories: Set<ScanCategory> = []) {
        self.init(paths: paths.map(PathMath.path(of:)), ruleIDs: ruleIDs, categories: categories)
    }

    private init(paths: [String], ruleIDs: Set<String>, categories: Set<ScanCategory>) {
        self.version = Self.currentVersion
        var unique: [String] = []
        for path in paths where !unique.contains(path) {
            unique.append(path)
        }
        self.paths = unique
        self.ruleIDs = ruleIDs
        self.categories = categories
    }

    public func isIgnored(_ item: ScanItem) -> Bool {
        if let ruleID = item.ruleID, ruleIDs.contains(ruleID) { return true }
        return categories.contains(item.category) || isIgnored(path: item.path)
    }

    public func isIgnored(path url: URL) -> Bool {
        let path = PathMath.path(of: url)
        return paths.contains { PathMath.isSameOrDescendant(path, of: $0) }
    }

    /// True when some ignored path lies inside `directory`, so it cannot be cleaned as a whole.
    public func containsIgnoredPath(within directory: URL) -> Bool {
        let path = PathMath.path(of: directory)
        return paths.contains { PathMath.isSameOrDescendant($0, of: path) }
    }

    /// The same list with one more path; a path already there is kept once.
    public func adding(path url: URL) -> IgnoreList {
        adding(pathStrings: [PathMath.path(of: url)])
    }

    /// The same list with more raw paths (e.g. managed `ignorePaths`, SPEC-020); existing entries are kept once.
    public func adding(pathStrings: [String]) -> IgnoreList {
        IgnoreList(paths: paths + pathStrings, ruleIDs: ruleIDs, categories: categories)
    }

    public func removing(path: String) -> IgnoreList {
        let removed = PathMath.normalized(path)
        return IgnoreList(paths: paths.filter { $0 != removed }, ruleIDs: ruleIDs, categories: categories)
    }
}

/// Where scanners and the Cleaner get the ignore list from. They ask every time they need
/// it, so a path the user ignores is respected from the next scan or clean on (REQ-SAF-03).
public protocol IgnoreListProviding: Sendable {
    var current: IgnoreList { get }
    /// True when the person's list exists but cannot be read. Nobody knows then what it protects,
    /// so the Cleaner moves nothing.
    var isUnreadable: Bool { get }
}

extension IgnoreList: IgnoreListProviding {
    /// A fixed list provides itself.
    public var current: IgnoreList { self }
    public var isUnreadable: Bool { false }
}

/// The user's ignore list, kept between launches. Changing it never touches the files it names.
public protocol IgnoreListStore: IgnoreListProviding {
    func add(path: URL) throws
    func remove(path: String) throws
}

/// An ignore-list store with extra read-only paths on top (managed `ignorePaths`,
/// SPEC-020 REQ-MDM-01): scanners and the Cleaner see the union; the wrapped store's own list
/// is only changed through the forwarded `add`/`remove` (user actions).
public final class UnionIgnoreListStore: IgnoreListStore, Sendable {
    private let store: any IgnoreListStore
    private let extraPaths: [String]

    /// `extraPaths` are written by an admin for every Mac, so `~` means this person's home.
    public init(store: any IgnoreListStore, extraPaths: [String], homeDirectory: URL) {
        self.store = store
        self.extraPaths = extraPaths.map {
            PathMath.normalized(PathMath.expandingTilde($0, homeDirectory: homeDirectory))
        }
    }

    public var current: IgnoreList {
        store.current.adding(pathStrings: extraPaths)
    }

    public var isUnreadable: Bool { store.isUnreadable }

    public func add(path: URL) throws {
        try store.add(path: path)
    }

    public func remove(path: String) throws {
        try store.remove(path: path)
    }
}
