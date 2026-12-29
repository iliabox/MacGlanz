// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// A known cloud-sync provider: where its folders are. The old place is a folder in the home folder
/// with a marker that proves the provider is installed (SPEC-018 §6: a renamed or moved folder is
/// not listed). The current place is `~/Library/CloudStorage`, which macOS manages itself.
public struct CloudProvider: Sendable, Equatable {
    public let name: String
    /// The synced folder, relative to the home folder.
    public let relativePath: String
    /// A file or folder (relative to home) that marks the provider as installed; nil = the folder itself.
    public let markerPath: String?
    /// Its folders in `~/Library/CloudStorage` are named this, or this and `-<account>`; nil = none.
    public let cloudStorageName: String?

    public init(name: String, relativePath: String, markerPath: String? = nil, cloudStorageName: String? = nil) {
        self.name = name
        self.relativePath = relativePath
        self.markerPath = markerPath
        self.cloudStorageName = cloudStorageName
    }
}

/// The providers MacGlanz knows (REQ-CLD-01).
public enum CloudProviders {
    public static let known: [CloudProvider] = [
        CloudProvider(name: CloudFolderReport.iCloudDrive, relativePath: "Library/Mobile Documents/com~apple~CloudDocs"),
        CloudProvider(name: "Dropbox", relativePath: "Dropbox", markerPath: ".dropbox/instance.db",
                      cloudStorageName: "Dropbox"),
        CloudProvider(name: "Google Drive", relativePath: "Google Drive",
                      markerPath: "Library/Application Support/Google/Drive", cloudStorageName: "GoogleDrive"),
        CloudProvider(name: "OneDrive", relativePath: "OneDrive", markerPath: "Library/Application Support/OneDrive",
                      cloudStorageName: "OneDrive")
    ]
}

/// Read-only analysis of the cloud-sync folders (SPEC-018). Walks each detected provider folder
/// (depth ≤ 12, symlinks never followed), sums local vs online-only bytes overall and per
/// top-level subfolder, and collects the downloaded files as evictable items, largest first,
/// capped. Never writes, never evicts.
public final class CloudStorageAnalyzer: CloudStorageAnalyzing {
    public static let maxDepth = 12
    /// Cap on the per-folder evictable-item list, so huge folders stay reviewable.
    public static let maxEvictableItems = 1000

    private let fileSystem: any FileAttributesReading & DirectoryListing
    private let flags: any CloudFileFlagReading
    private let providers: [CloudProvider]
    private let chosenRoots: @Sendable () -> [URL]

    /// `chosenRoots`: the folders the person chose in the App Store edition. The sandbox may not list
    /// `~/Library/CloudStorage`, so a provider folder chosen in it is found through them.
    public init(
        fileSystem: any FileAttributesReading & DirectoryListing,
        flags: any CloudFileFlagReading,
        providers: [CloudProvider] = CloudProviders.known,
        chosenRoots: @escaping @Sendable () -> [URL] = { [] }
    ) {
        self.fileSystem = fileSystem
        self.flags = flags
        self.providers = providers
        self.chosenRoots = chosenRoots
    }

    public func analyze(home: URL) async -> CloudStorageReport {
        var folders: [CloudFolderReport] = []
        var unreadable: [String] = []
        let managed = cloudStorageEntries(home: home, unreadable: &unreadable)
        for provider in providers {
            for folder in providerFolders(provider, home: home, managed: managed) {
                // A folder we cannot list is reported as unreadable, not an error (§6).
                guard (try? fileSystem.contentsOfDirectory(at: folder)) != nil else {
                    unreadable.append(PathMath.path(of: folder))
                    continue
                }
                folders.append(analyzeFolder(provider, folder: folder))
            }
        }
        return CloudStorageReport(folders: folders, unreadable: unreadable)
    }

    /// The folders in `~/Library/CloudStorage`: the listed ones and the chosen ones. When it cannot
    /// be listed and nothing in it was chosen, it is added to `unreadable`.
    private func cloudStorageEntries(home: URL, unreadable: inout [String]) -> [URL] {
        let root = home.appending(path: "Library/CloudStorage", directoryHint: .isDirectory)
        guard isDirectory(root) else { return [] }
        let rootPath = PathMath.path(of: root)
        let chosen = chosenRoots().filter { PathMath.path(of: $0.deletingLastPathComponent()) == rootPath }
        let listed = try? fileSystem.contentsOfDirectory(at: root)
        if listed == nil && chosen.isEmpty { unreadable.append(rootPath) }
        var seen: Set<String> = []
        return ((listed ?? []) + chosen)
            .filter { seen.insert(PathMath.path(of: $0)).inserted && isDirectory($0) }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    /// The old folder when it is detected, then this provider's folders in `~/Library/CloudStorage`.
    /// An old path that macOS turned into a link is not a folder, so nothing is counted twice.
    private func providerFolders(_ provider: CloudProvider, home: URL, managed: [URL]) -> [URL] {
        let old = home.appending(path: provider.relativePath, directoryHint: .isDirectory)
        var found = isDetected(provider, folder: old, home: home) ? [old] : []
        if let name = provider.cloudStorageName {
            found += managed.filter { $0.lastPathComponent == name || $0.lastPathComponent.hasPrefix(name + "-") }
        }
        return found
    }

    /// The old folder counts only when it exists and its marker proves it is installed.
    private func isDetected(_ provider: CloudProvider, folder: URL, home: URL) -> Bool {
        guard isDirectory(folder) else { return false }
        guard let markerPath = provider.markerPath else { return true }
        return (try? fileSystem.attributes(of: home.appending(path: markerPath, directoryHint: .inferFromPath))) != nil
    }

    private func isDirectory(_ url: URL) -> Bool {
        (try? fileSystem.attributes(of: url)).map { $0.kind == .directory } ?? false
    }

    private func analyzeFolder(_ provider: CloudProvider, folder: URL) -> CloudFolderReport {
        var localBytes: Int64 = 0
        var onlineOnlyBytes: Int64 = 0
        var reclaimableBytes: Int64 = 0
        var fileCount = 0
        var evictable: [CloudItem] = []
        var subfolders: [String: SubfolderTotals] = [:]
        walk(folder, depth: 0) { item in
            fileCount += 1
            let onlineOnly = flags.isOnlineOnly(item.url)
            if onlineOnly {
                onlineOnlyBytes += item.logicalSize
            } else {
                localBytes += item.size
                reclaimableBytes += item.freeable
                evictable.append(CloudItem(
                    path: PathMath.path(of: item.url), size: item.size, onlineOnly: false, freeableSize: item.freeable
                ))
            }
            let top = topLevelComponent(of: item.url, under: folder)
            var sub = subfolders[top, default: SubfolderTotals()]
            if onlineOnly {
                sub.onlineOnlyBytes += item.logicalSize
            } else {
                sub.localBytes += item.size
            }
            sub.fileCount += 1
            subfolders[top] = sub
        }
        let subReports = subfolders
            .map {
                CloudSubfolderReport(
                    name: $0.key, localBytes: $0.value.localBytes,
                    onlineOnlyBytes: $0.value.onlineOnlyBytes, fileCount: $0.value.fileCount
                )
            }
            .sorted { $0.localBytes > $1.localBytes }
        let capped = Array(evictable.sorted { $0.size > $1.size }.prefix(Self.maxEvictableItems))
        return CloudFolderReport(
            provider: provider.name,
            path: PathMath.path(of: folder),
            localBytes: localBytes,
            onlineOnlyBytes: onlineOnlyBytes,
            fileCount: fileCount,
            reclaimableBytes: reclaimableBytes,
            subfolders: subReports,
            evictableItems: capped
        )
    }

    /// The first path component of `url` below `root` (the file itself for files directly in root).
    private func topLevelComponent(of url: URL, under root: URL) -> String {
        let path = PathMath.path(of: url)
        let rootPath = PathMath.path(of: root)
        let relative = path.hasPrefix(rootPath + "/") ? String(path.dropFirst(rootPath.count + 1)) : path
        return relative.split(separator: "/").first.map(String.init) ?? relative
    }

    private struct WalkItem {
        let url: URL
        let size: Int64
        let freeable: Int64
        /// What an online-only file holds; on disk it takes about nothing.
        let logicalSize: Int64
    }

    /// Running totals of one top-level subfolder.
    private struct SubfolderTotals {
        var localBytes: Int64 = 0
        var onlineOnlyBytes: Int64 = 0
        var fileCount = 0
    }

    /// Depth-first walk; symlinks are never followed, unreadable subfolders are skipped.
    private func walk(_ directory: URL, depth: Int, into visit: (WalkItem) -> Void) {
        guard depth <= Self.maxDepth else { return }
        guard let entries = try? fileSystem.contentsOfDirectory(at: directory) else { return }
        for entry in entries.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            guard let attributes = try? fileSystem.attributes(of: entry) else { continue }
            switch attributes.kind {
            case .file:
                visit(WalkItem(
                    url: entry, size: attributes.size, freeable: attributes.freeable, logicalSize: attributes.logicalSize
                ))
            case .directory:
                walk(entry, depth: depth + 1, into: visit)
            case .symbolicLink, .other:
                break
            }
        }
    }
}
