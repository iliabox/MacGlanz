// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// One indexed path and its size in a disk snapshot (SPEC-015 §4).
public struct PathSize: Codable, Sendable, Equatable, Hashable {
    /// Standardized absolute path (`PathMath.path(of:)`).
    public let path: String
    public let size: Int64

    public init(path: String, size: Int64) {
        self.path = path
        self.size = size
    }
}

/// A snapshot of the disk index: path → size, sorted by path (SPEC-015 REQ-HST-01 §4).
public struct DiskSnapshot: Codable, Sendable, Equatable, Hashable {
    public let takenAt: Date
    /// Sorted by path, so two snapshots diff in one linear pass (REQ-HST-06).
    public let entries: [PathSize]

    public init(takenAt: Date, entries: [PathSize]) {
        self.takenAt = takenAt
        self.entries = entries
    }
}

/// What changed between two snapshots (SPEC-015 REQ-HST-02 §4).
public struct DiskDiff: Sendable, Equatable {
    /// A size change of an existing path: `delta` > 0 grew, < 0 shrank.
    public struct Change: Sendable, Equatable, Hashable {
        public let path: String
        public let delta: Int64

        public init(path: String, delta: Int64) {
            self.path = path
            self.delta = delta
        }
    }

    /// Present in the newer snapshot only, in path order.
    public let added: [PathSize]
    /// Present in the older snapshot only, in path order.
    public let removed: [PathSize]
    /// Size increased, largest |delta| first.
    public let grown: [Change]
    /// Size decreased, largest |delta| first.
    public let shrunken: [Change]

    public init(added: [PathSize], removed: [PathSize], grown: [Change], shrunken: [Change]) {
        self.added = added
        self.removed = removed
        self.grown = grown
        self.shrunken = shrunken
    }
}

/// Diffs two snapshots in one merge-join over their sorted entries (SPEC-015 REQ-HST-02/06).
public struct DiskDiffer: Sendable {
    public init() {}

    public func diff(_ older: DiskSnapshot, _ newer: DiskSnapshot) -> DiskDiff {
        var added: [PathSize] = []
        var removed: [PathSize] = []
        var grown: [DiskDiff.Change] = []
        var shrunken: [DiskDiff.Change] = []
        var oldIndex = 0
        var newIndex = 0
        while oldIndex < older.entries.count || newIndex < newer.entries.count {
            let oldEntry = oldIndex < older.entries.count ? older.entries[oldIndex] : nil
            let newEntry = newIndex < newer.entries.count ? newer.entries[newIndex] : nil
            if let oldEntry, let newEntry, oldEntry.path == newEntry.path {
                if newEntry.size != oldEntry.size {
                    let change = DiskDiff.Change(path: oldEntry.path, delta: newEntry.size - oldEntry.size)
                    if newEntry.size > oldEntry.size { grown.append(change) } else { shrunken.append(change) }
                }
                oldIndex += 1
                newIndex += 1
            } else if let oldEntry, (newEntry.map { oldEntry.path < $0.path } ?? true) {
                removed.append(oldEntry)
                oldIndex += 1
            } else if let newEntry {
                added.append(newEntry)
                newIndex += 1
            }
        }
        grown.sort { abs($0.delta) > abs($1.delta) }
        shrunken.sort { abs($0.delta) > abs($1.delta) }
        return DiskDiff(added: added, removed: removed, grown: grown, shrunken: shrunken)
    }
}

/// How many snapshots are kept: the newest `daily` plus the newest one per ISO week,
/// up to `weekly` weeks (SPEC-015 REQ-HST-04). Default: 30 daily + 12 weekly.
public struct RetentionPolicy: Sendable, Equatable {
    public let daily: Int
    public let weekly: Int

    public static let `default` = RetentionPolicy(daily: 30, weekly: 12)

    public init(daily: Int, weekly: Int) {
        self.daily = daily
        self.weekly = weekly
    }

    /// The snapshots to keep, newest first: the two newest, then the last one of each of `daily`
    /// days, and before those the last one of each of `weekly` weeks.
    public func select(_ snapshots: [DiskSnapshot]) -> [DiskSnapshot] {
        let calendar = Calendar(identifier: .iso8601)
        var kept: [DiskSnapshot] = []
        var days: Set<Date> = []
        var weeks: Set<String> = []
        for (index, snapshot) in snapshots.sorted(by: { $0.takenAt > $1.takenAt }).enumerated() {
            let day = calendar.startOfDay(for: snapshot.takenAt)
            var keeps = index < 2
            if days.contains(day) {
                // An earlier scan of a day already kept.
            } else if days.count < daily {
                days.insert(day)
                keeps = true
            } else if weeks.count < weekly, let key = Self.weekKey(of: snapshot.takenAt), !weeks.contains(key) {
                weeks.insert(key)
                keeps = true
            }
            if keeps { kept.append(snapshot) }
        }
        return kept
    }

    private static func weekKey(of date: Date) -> String? {
        let components = Calendar(identifier: .iso8601).dateComponents([.yearForWeekOfYear, .weekOfYear], from: date)
        guard let year = components.yearForWeekOfYear, let week = components.weekOfYear else { return nil }
        return "\(year)-W\(week)"
    }
}

/// Persists disk snapshots locally (SPEC-015 REQ-HST-01/05: local-only, compressed).
public protocol SnapshotStore: Sendable {
    func save(_ snapshot: DiskSnapshot) throws
    /// All stored snapshots, newest first.
    func snapshots() throws -> [DiskSnapshot]
    /// Deletes every snapshot outside the retention selection.
    func prune(keeping policy: RetentionPolicy) throws
}

/// Builds a `DiskSnapshot` from the live file tree (SPEC-015 REQ-HST-01): one read-only walk
/// of `root` collecting the top entries by size. Implementations never write to the file system.
public protocol SnapshotCapturing: Sendable {
    func capture(root: URL, takenAt: Date) async -> DiskSnapshot
}

/// The changes of one top-level folder between two snapshots, for the Changes view
/// (SPEC-015 REQ-HST-02: grouped by top-level folder).
public struct FolderChanges: Sendable, Equatable, Identifiable {
    public let id: String
    /// Top-level folder name relative to the home folder, e.g. "Downloads".
    public let folder: String
    /// Net change of the folder in bytes.
    public let delta: Int64
    /// The folder's changes (added/removed count as +size/−size), sorted by |delta| descending.
    public let changes: [DiskDiff.Change]

    public init(folder: String, delta: Int64, changes: [DiskDiff.Change]) {
        self.id = folder
        self.folder = folder
        self.delta = delta
        self.changes = changes
    }
}

/// A diff summarized for display (SPEC-015 REQ-HST-02/03): the total change and the per
/// top-level-folder groups, largest |delta| first.
public struct ChangesSummary: Sendable, Equatable {
    public let totalDelta: Int64
    public let folders: [FolderChanges]

    public init(totalDelta: Int64, folders: [FolderChanges]) {
        self.totalDelta = totalDelta
        self.folders = folders
    }

    /// Groups every change of `diff` under the top-level folder of its path (relative to `home`).
    public static func summarize(_ diff: DiskDiff, home: URL) -> ChangesSummary {
        var groups: [String: (delta: Int64, changes: [DiskDiff.Change])] = [:]
        // Once: standardizing a path asks the disk.
        let homePath = PathMath.path(of: home)
        func add(_ path: String, _ delta: Int64) {
            let folder = topLevelFolder(of: path, homePath: homePath)
            // In place: a copy taken out of the dictionary would copy the whole array for every change.
            groups[folder, default: (delta: 0, changes: [])].delta += delta
            groups[folder, default: (delta: 0, changes: [])].changes.append(DiskDiff.Change(path: path, delta: delta))
        }
        for entry in diff.added { add(entry.path, entry.size) }
        for entry in diff.removed { add(entry.path, -entry.size) }
        for change in diff.grown { add(change.path, change.delta) }
        for change in diff.shrunken { add(change.path, change.delta) }
        let folders = groups
            .map { folder, group in
                FolderChanges(folder: folder, delta: group.delta, changes: group.changes.sorted { abs($0.delta) > abs($1.delta) })
            }
            .sorted { abs($0.delta) > abs($1.delta) }
        return ChangesSummary(totalDelta: folders.reduce(0) { $0 + $1.delta }, folders: folders)
    }

    /// "Downloads" for "<home>/Downloads/movie.mkv"; the full path outside the home folder.
    static func topLevelFolder(of path: String, homePath: String) -> String {
        guard path != homePath, PathMath.isSameOrDescendant(path, of: homePath) else { return path }
        var rest = String(path.dropFirst(homePath.count))
        if rest.hasPrefix("/") { rest.removeFirst() }
        return rest.split(separator: "/").first.map(String.init) ?? path
    }
}
