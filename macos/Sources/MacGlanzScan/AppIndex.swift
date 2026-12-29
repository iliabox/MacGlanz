// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import CoreServices
import Foundation
import MacGlanzCore

/// The apps in the given folders and one folder level below them, like /Applications/Utilities
/// (SPEC-007 REQ-APP-01). Apps inside apps are helpers and are not listed. Read only.
public struct AppIndex: AppIndexing {
    private let fileSystem: any FileAttributesReading & DirectoryListing & FileDataReading
    private let metadata: any BundleMetadataReading
    private let diskIndex: any DiskIndexing
    private let roots: [URL]

    public init(
        fileSystem: any FileAttributesReading & DirectoryListing & FileDataReading, metadata: any BundleMetadataReading,
        diskIndex: any DiskIndexing, roots: [URL]
    ) {
        self.fileSystem = fileSystem
        self.metadata = metadata
        self.diskIndex = diskIndex
        self.roots = roots
    }

    public func allApps() -> [AppInfo] {
        let found = roots.flatMap { bundles(in: $0, depth: 0) }
        let workers = ParallelWalk()
        return workers.run { workers.map(found, atDepth: 0) { app(at: $0) } }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private func bundles(in folder: URL, depth: Int) -> [URL] {
        guard let children = try? fileSystem.contentsOfDirectory(at: folder) else { return [] }
        return children.flatMap { child -> [URL] in
            guard (try? fileSystem.attributes(of: child))?.kind == .directory else { return [] }
            if child.pathExtension.lowercased() == "app" { return [child] }
            return depth == 0 ? bundles(in: child, depth: 1) : []
        }
    }

    private func app(at bundle: URL) -> AppInfo {
        let info = metadata.metadata(ofBundleAt: bundle)
        let fallbackName = bundle.deletingPathExtension().lastPathComponent
        let sizes = diskIndex.sizes(of: bundle)
        return AppInfo(
            bundleID: info?.bundleID ?? "", name: info?.name.flatMap { $0.isEmpty ? nil : $0 } ?? fallbackName,
            path: bundle, version: info?.version ?? "", size: sizes.onDisk, lastUsed: info?.lastUsed,
            freeableSize: sizes.freeable
        )
    }
}

/// Reads an app's Info.plist through the given file system, and when it was last opened
/// through the given port.
public struct BundleMetadataReader: BundleMetadataReading {
    private let fileSystem: any FileAttributesReading & DirectoryListing & FileDataReading
    private let lastUsedReader: any LastUsedReading

    public init(fileSystem: any FileAttributesReading & DirectoryListing & FileDataReading, lastUsed: any LastUsedReading) {
        self.fileSystem = fileSystem
        self.lastUsedReader = lastUsed
    }

    public func metadata(ofBundleAt url: URL) -> BundleMetadata? {
        let plistURL = url.appending(components: "Contents", "Info.plist")
        guard let data = try? fileSystem.data(contentsOf: plistURL),
              let info = AppInfoPlist.decode(data)
        else { return nil }
        let name = info.displayName ?? info.name
        return BundleMetadata(
            bundleID: info.bundleIdentifier, name: name,
            version: info.shortVersionString, lastUsed: lastUsedReader.lastUsed(url)
        )
    }
}

/// The real Spotlight reader for `kMDItemLastUsedDate`. Infrastructure adapter.
public struct SpotlightLastUsed: LastUsedReading {
    public init() {}

    public func lastUsed(_ url: URL) -> Date? {
        guard let item = MDItemCreateWithURL(kCFAllocatorDefault, url as CFURL) else { return nil }
        return MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date
    }
}
