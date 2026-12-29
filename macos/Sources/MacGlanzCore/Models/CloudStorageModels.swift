// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// One file inside a cloud-synced folder (SPEC-018 §4).
public struct CloudItem: Sendable, Equatable, Codable {
    public let path: String
    /// Bytes on the local disk; about nothing for an online-only item.
    public let size: Int64
    /// What evicting it is sure to free: less when it shares space through clones or hard links.
    public let freeableSize: Int64
    /// True for "online-only" items that are not downloaded (REQ-CLD-03).
    public let onlineOnly: Bool

    public init(path: String, size: Int64, onlineOnly: Bool, freeableSize: Int64? = nil) {
        self.path = path
        self.size = size
        self.freeableSize = freeableSize ?? size
        self.onlineOnly = onlineOnly
    }
}

/// The top-level subfolder breakdown of one provider folder (REQ-CLD-02, like the Space Map).
public struct CloudSubfolderReport: Sendable, Equatable, Codable {
    public let name: String
    public let localBytes: Int64
    public let onlineOnlyBytes: Int64
    public let fileCount: Int

    public init(name: String, localBytes: Int64, onlineOnlyBytes: Int64, fileCount: Int) {
        self.name = name
        self.localBytes = localBytes
        self.onlineOnlyBytes = onlineOnlyBytes
        self.fileCount = fileCount
    }
}

/// One cloud-sync folder's report (SPEC-018 §4).
public struct CloudFolderReport: Sendable, Equatable, Codable {
    public static let iCloudDrive = "iCloud Drive"
    /// Only iCloud Drive: the system gives other apps no way to remove another provider's downloads.
    public var canEvict: Bool { provider == Self.iCloudDrive }

    public let provider: String
    public let path: String
    /// Bytes of downloaded (local) files.
    public let localBytes: Int64
    /// Length of the content of online-only files: what the cloud holds and this disk does not.
    public let onlineOnlyBytes: Int64
    public let fileCount: Int
    /// Estimate of what evicting local copies could reclaim: the local bytes that no clone or hard
    /// link shares (REQ-CLD-04). The OS may refuse individual items.
    public let reclaimableBytes: Int64
    public let subfolders: [CloudSubfolderReport]
    /// Downloaded files that could be evicted, largest first, capped (see the analyzer).
    public let evictableItems: [CloudItem]

    public init(
        provider: String, path: String, localBytes: Int64, onlineOnlyBytes: Int64, fileCount: Int,
        reclaimableBytes: Int64, subfolders: [CloudSubfolderReport], evictableItems: [CloudItem]
    ) {
        self.provider = provider
        self.path = path
        self.localBytes = localBytes
        self.onlineOnlyBytes = onlineOnlyBytes
        self.fileCount = fileCount
        self.reclaimableBytes = reclaimableBytes
        self.subfolders = subfolders
        self.evictableItems = evictableItems
    }
}

/// The whole analysis (SPEC-018 §5).
public struct CloudStorageReport: Sendable, Equatable, Codable {
    public let folders: [CloudFolderReport]
    /// Provider folders that exist but cannot be read (no permission): listed, not an error (§6).
    public let unreadable: [String]
    public let warnings: [String]

    public init(folders: [CloudFolderReport] = [], unreadable: [String] = [], warnings: [String] = []) {
        self.folders = folders
        self.unreadable = unreadable
        self.warnings = warnings
    }
}

/// Read-only analysis of the cloud-sync folders (SPEC-018 §5). Never evicts anything.
public protocol CloudStorageAnalyzing: Sendable {
    func analyze(home: URL) async -> CloudStorageReport
}

/// Evicts one item's local copy through the OS's own mechanism (SPEC-018 REQ-CLD-04/05):
/// production uses `brctl evict`; tests use a fake.
public protocol CloudEvicting: Sendable {
    func evict(_ url: URL) throws
}

/// Online-only detection via file flags / `NSURLIsUbiquitousItemKey` (REQ-CLD-03), read-only.
public protocol CloudFileFlagReading: Sendable {
    /// True when the file is a cloud placeholder that is not downloaded.
    func isOnlineOnly(_ url: URL) -> Bool
}
