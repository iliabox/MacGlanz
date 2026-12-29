// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// What kind of space an item takes (SPEC-003 §4).
public enum ScanCategory: String, Codable, Sendable, CaseIterable {
    case systemJunk
    case trash
    case largeOldFiles
    case duplicates
    case appLeftovers
    case browserData
    case other
}

/// One thing a scanner found. Every item names the rule that found it (CON-01).
/// Which file a path pointed at when it was scanned: device and inode (SPEC-022 REQ-SEC-03).
/// The Cleaner compares it again at move time, so a file swapped after the review is not moved.
public struct FileIdentity: Codable, Sendable, Hashable {
    public let device: UInt64
    public let inode: UInt64

    public init(device: UInt64, inode: UInt64) {
        self.device = device
        self.inode = inode
    }
}

public struct ScanItem: Identifiable, Codable, Sendable, Hashable {
    public let id: UUID
    public let path: URL
    /// What removing the item is sure to free; every total, question and history figure adds these.
    public let size: Int64
    /// What the item takes on disk, when that is more than `size` (clones and hard links).
    public let diskSize: Int64?
    /// What the item takes on disk, whether or not removing it frees all of it.
    public var sizeOnDisk: Int64 { diskSize ?? size }
    public let category: ScanCategory
    public let ruleID: String?
    public let discoveredAt: Date
    /// Last change of the content, when the scanner read it (large & old files, SPEC-005).
    public let modifiedAt: Date?
    /// SPEC-021: set by the tmp scanner when the file must not be offered (open or recently
    /// modified); the Cleaner skips such items again. Nil = cleanable. Optional, so stored
    /// reports and history decode unchanged.
    public let skipReason: SkipReason?
    /// SPEC-022 REQ-SEC-03: the file this path was when scanned. Optional, so stored reports and
    /// history decode unchanged; an item without it cannot be proven unchanged (and an agent policy
    /// never takes it).
    public let fileID: FileIdentity?

    public init(
        id: UUID = UUID(),
        path: URL,
        size: Int64,
        category: ScanCategory,
        ruleID: String? = nil,
        discoveredAt: Date = Date(),
        modifiedAt: Date? = nil,
        skipReason: SkipReason? = nil,
        fileID: FileIdentity? = nil,
        diskSize: Int64? = nil
    ) {
        self.id = id
        self.path = path
        self.size = size
        self.diskSize = diskSize.flatMap { $0 > size ? $0 : nil }
        self.category = category
        self.ruleID = ruleID
        self.discoveredAt = discoveredAt
        self.modifiedAt = modifiedAt
        self.skipReason = skipReason
        self.fileID = fileID
    }
}

/// The result of one scanner run (REQ-SCAN-04).
public struct ScanReport: Codable, Sendable, Equatable {
    public let module: String
    public let items: [ScanItem]
    public let totalBytes: Int64
    public let startedAt: Date
    public let finishedAt: Date
    public let warnings: [String]

    public init(module: String, items: [ScanItem], startedAt: Date, finishedAt: Date, warnings: [String] = []) {
        self.module = module
        self.items = items
        self.totalBytes = items.reduce(0) { $0 + $1.size }
        self.startedAt = startedAt
        self.finishedAt = finishedAt
        self.warnings = warnings
    }
}

/// Who started a scan; it decides the scan's priority (SPEC-003 REQ-SCN-02).
public enum ScanTrigger: String, Sendable, Equatable {
    /// The user pressed Scan.
    case user
    /// A schedule or the menu bar agent started it (SPEC-010, SPEC-013).
    case automatic
}

/// Input shared by all scanners (SPEC-003 §5).
public struct ScanContext: Sendable {
    public let roots: [URL]
    public let minSize: Int64
    public let olderThan: Date?
    public let trigger: ScanTrigger

    public init(roots: [URL] = [], minSize: Int64 = 0, olderThan: Date? = nil, trigger: ScanTrigger = .user) {
        self.roots = roots
        self.minSize = minSize
        self.olderThan = olderThan
        self.trigger = trigger
    }
}

/// A read-only scan module (REQ-SCN-06). Progress goes from 0 to 1.
public protocol Scanning: Sendable {
    var name: String { get }
    func scan(_ context: ScanContext, progress: @escaping @Sendable (Double) -> Void) async -> ScanReport
}

/// One `lsof` pass worth of in-use absolute paths (SPEC-021 REQ-TMP-03). The real adapter
/// lives in MacGlanzSystem (`LsofOpenFileChecker`); tests use a fake.
public protocol OpenFileChecking: Sendable {
    func inUsePaths() async throws -> Set<String>
}

/// No in-use detection (previews, catalogs without a checker): nothing counts as in use.
public struct NoOpenFileChecking: OpenFileChecking {
    public init() {}
    public func inUsePaths() async throws -> Set<String> { [] }
}

extension Scanning {
    public func scan(_ context: ScanContext) async -> ScanReport {
        await scan(context) { _ in }
    }
}

/// What a file or folder takes on disk, and how much of that removing it is sure to free.
public struct DiskSizes: Sendable, Equatable {
    public let onDisk: Int64
    public let freeable: Int64

    public init(onDisk: Int64, freeable: Int64? = nil) {
        self.onDisk = onDisk
        self.freeable = min(onDisk, max(0, freeable ?? onDisk))
    }
}

/// Size of a file or a whole folder on disk (SPEC-003 §5).
public protocol DiskIndexing: Sendable {
    func size(of path: URL) -> Int64
    /// Both figures from one walk, for whatever offers to remove the item.
    func sizes(of path: URL) -> DiskSizes
    /// The size right now, and whether it is the whole size: `complete` is false when the walk hit
    /// its depth limit or could not read a folder, so `bytes` may be too small (SPEC-022 REQ-SEC-06).
    func measure(of path: URL) -> (bytes: Int64, complete: Bool)
    /// `measure(of:)` with the `excluded` folders inside `path` left out, for showing how space is
    /// used: here a folder that does not exist is a complete zero.
    func measure(of path: URL, excluding excluded: [URL]) -> (bytes: Int64, complete: Bool)
    /// When the newest file in the item was changed; nil when any part of it cannot tell.
    func newestChange(of path: URL) -> Date?
}

extension DiskIndexing {
    /// Knows of nothing shared.
    public func sizes(of path: URL) -> DiskSizes { DiskSizes(onDisk: size(of: path)) }
    public func measure(of path: URL) -> (bytes: Int64, complete: Bool) { (size(of: path), true) }
    public func newestChange(of path: URL) -> Date? { nil }

    /// For an index that cannot skip while it walks: the excluded folders are measured on their own
    /// and taken away.
    public func measure(of path: URL, excluding excluded: [URL]) -> (bytes: Int64, complete: Bool) {
        let whole = measure(of: path)
        let inside = excluded.filter { PathMath.isSameOrDescendant(PathMath.path(of: $0), of: PathMath.path(of: path)) }
        return (max(0, whole.bytes - inside.reduce(0) { $0 + measure(of: $1).bytes }), whole.complete)
    }
}

/// Builds the scan modules by name, for the app and the `macglanz-cli` command (SPEC-011 REQ-CLI-02).
public protocol ScanModuleProviding: Sendable {
    var moduleNames: [String] { get }
    /// The modules that together scan everything once, when the caller names none.
    var defaultScanModules: [String] { get }
    /// The modules an AI agent's clean plan uses when it names none: only what a person can
    /// review, never the person's own large or old files (SPEC-016 REQ-MCP-05).
    var defaultPlanModules: [String] { get }
    /// A scanner for `module`, nil for an unknown name. `root` replaces the folders it starts
    /// from (for `junk`, the home folder its rules start from). Throws if its rules cannot be read.
    func scanner(for module: String, root: URL?) throws -> (any Scanning)?
}

/// Stores scan reports so `clean --report <id>` can reference a past scan (SPEC-011 §10).
public protocol ReportStore: Sendable {
    /// Stores the report and returns its id.
    func save(_ report: ScanReport) throws -> UUID
    /// The stored report with this id, nil when there is none.
    func report(id: UUID) throws -> ScanReport?
    /// All stored reports, newest first.
    func reports() throws -> [ScanReport]
}
