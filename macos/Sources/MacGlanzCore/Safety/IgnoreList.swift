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

    /// Case is ignored, as on the Mac's disk: `~/library/x` and `~/Library/x` are one folder.
    public func isIgnored(path url: URL) -> Bool {
        guard !paths.isEmpty else { return false }
        return isIgnored(standardizedPath: PathMath.path(of: url))
    }

    /// `isIgnored(path:)` for a caller that already has `PathMath.path(of:)`, as a walk does.
    public func isIgnored(standardizedPath: String) -> Bool {
        guard !paths.isEmpty else { return false }
        let path = Self.comparable(standardizedPath)
        return paths.contains { PathMath.isSameOrDescendant(path, of: Self.comparable($0)) }
    }

    /// A path as the text comparisons here take it.
    private static func comparable(_ path: String) -> String {
        PathMath.withoutMagicPrefix(path).lowercased()
    }

    /// Like `isIgnored(path:)`, but a path and the ignored entries also count when they name the same
    /// place through a symbolic link (SPEC-022 REQ-SEC-10). It reads the disk, so scanners use it for
    /// rule roots and for what they report, not for every file they walk past.
    public func isIgnoredResolving(path url: URL) -> Bool {
        if isIgnored(path: url) { return true }
        guard !paths.isEmpty else { return false }
        let ignored = paths.flatMap { ProtectedPaths.variants(of: URL(filePath: $0)) }
        return ProtectedPaths.variants(of: url).contains { candidate in
            ignored.contains { PathMath.isSameOrDescendant(candidate, of: $0) }
        }
    }

    /// True when some ignored path lies inside `directory`, so it cannot be cleaned as a whole.
    public func containsIgnoredPath(within directory: URL) -> Bool {
        guard !paths.isEmpty else { return false }
        let path = Self.comparable(PathMath.path(of: directory))
        return paths.contains { PathMath.isSameOrDescendant(Self.comparable($0), of: path) }
    }

    /// The last check before a move: true when moving the item would move something ignored, which
    /// includes an ignored path inside a folder. Symbolic links are resolved, because an item can
    /// come from a report written elsewhere and name the same place in another way.
    public func forbidsMoving(_ item: ScanItem) -> Bool {
        if isIgnored(item) { return true }
        guard !paths.isEmpty else { return false }
        let ignored = paths.flatMap { ProtectedPaths.variants(of: URL(filePath: $0)) }
        return ProtectedPaths.variants(of: item.path).contains { candidate in
            ignored.contains { PathMath.isSameOrDescendant(candidate, of: $0) || PathMath.isSameOrDescendant($0, of: candidate) }
        }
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
