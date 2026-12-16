// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// A known cloud-sync provider: its folder under the home folder and a marker that proves the
/// provider is actually installed (SPEC-018 §6: a renamed or moved folder is not listed).
public struct CloudProvider: Sendable, Equatable {
    public let name: String
    /// The synced folder, relative to the home folder.
    public let relativePath: String
    /// A file or folder (relative to home) that marks the provider as installed; nil = the folder itself.
    public let markerPath: String?

    public init(name: String, relativePath: String, markerPath: String? = nil) {
        self.name = name
        self.relativePath = relativePath
        self.markerPath = markerPath
    }
}

/// The providers MacGlanz knows (REQ-CLD-01).
public enum CloudProviders {
    public static let known: [CloudProvider] = [
        CloudProvider(name: "iCloud Drive", relativePath: "Library/Mobile Documents/com~apple~CloudDocs"),
        CloudProvider(name: "Dropbox", relativePath: "Dropbox", markerPath: ".dropbox/instance.db"),
        CloudProvider(name: "Google Drive", relativePath: "Google Drive",
                      markerPath: "Library/Application Support/Google/Drive"),
        CloudProvider(name: "OneDrive", relativePath: "OneDrive", markerPath: "Library/Application Support/OneDrive")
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

    private let fileSystem: any FileSystemProviding
    private let flags: any CloudFileFlagReading
    private let providers: [CloudProvider]

    public init(
        fileSystem: any FileSystemProviding,
        flags: any CloudFileFlagReading,
        providers: [CloudProvider] = CloudProviders.known
    ) {
        self.fileSystem = fileSystem
        self.flags = flags
        self.providers = providers
    }

    public func analyze(home: URL) async -> CloudStorageReport {
        var folders: [CloudFolderReport] = []
        var unreadable: [String] = []
        for provider in providers {
            let folder = home.appending(path: provider.relativePath, directoryHint: .isDirectory)
            guard isDetected(provider, folder: folder, home: home) else { continue }
            // A folder we cannot list is reported as unreadable, not an error (§6).
            guard (try? fileSystem.contentsOfDirectory(at: folder)) != nil else {
                unreadable.append(PathMath.path(of: folder))
                continue
            }
            folders.append(analyzeFolder(provider, folder: folder))
        }
        return CloudStorageReport(folders: folders, unreadable: unreadable)
    }

    /// A provider is listed only when its folder exists and its marker proves it is installed.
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
        var fileCount = 0
        var evictable: [CloudItem] = []
        var subfolders: [String: SubfolderTotals] = [:]
        walk(folder, depth: 0) { item in
            fileCount += 1
            let onlineOnly = flags.isOnlineOnly(item.url)
            if onlineOnly {
                onlineOnlyBytes += item.size
            } else {
                localBytes += item.size
                evictable.append(CloudItem(path: PathMath.path(of: item.url), size: item.size, onlineOnly: false))
            }
            let top = topLevelComponent(of: item.url, under: folder)
            var sub = subfolders[top, default: SubfolderTotals()]
            if onlineOnly {
                sub.onlineOnlyBytes += item.size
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
            reclaimableBytes: localBytes,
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
                visit(WalkItem(url: entry, size: attributes.size))
            case .directory:
                walk(entry, depth: depth + 1, into: visit)
            case .symbolicLink, .other:
                break
            }
        }
    }
}
