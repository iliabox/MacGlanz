// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import Observation

/// How full the startup disk is: the bar and numbers of Smart Scan and the sidebar.
@MainActor
@Observable
public final class DiskUsageModel {
    struct Dependencies {
        let health: any HealthChecking
        let diskIndex: any DiskIndexing
        let homeDirectory: URL
    }

    /// Sample segments, shown until the disk was read.
    public let storage: [StorageSegment]
    public let capacity: Int64
    /// Real startup-disk reading; nil until read or in previews.
    public internal(set) var diskInfo: DiskCapacity?
    /// Real per-category sizes measured after a scan; nil until then.
    public internal(set) var storageCategories: [StorageSegment]?
    private let dependencies: Dependencies?

    init(storage: [StorageSegment], capacity: Int64, _ dependencies: Dependencies?) {
        self.storage = storage
        self.capacity = capacity
        self.dependencies = dependencies
    }

    /// Real used space when the disk was read; otherwise the sample segments.
    public var usedSpace: Int64 {
        if let diskInfo { return max(0, diskInfo.total - diskInfo.available) }
        return storage.reduce(0) { $0 + $1.size }
    }

    /// Real free space when the disk was read; otherwise derived from the sample capacity.
    public var freeSpace: Int64 {
        if let diskInfo { return diskInfo.available }
        return max(0, capacity - usedSpace)
    }

    /// Real total capacity when the disk was read; otherwise the sample capacity.
    public var diskCapacity: Int64 {
        if let diskInfo { return diskInfo.total }
        return capacity
    }

    /// Reads the real startup-disk usage off the main thread.
    public func refreshDiskUsage() async {
        guard let health = dependencies?.health else { return }
        diskInfo = await Task.detached { health.status().disk }.value
    }

    /// The storage segments to show: real categories after a scan; before it, the preview
    /// segments scaled to the real used space, so the bar is full and colored instead of a
    /// mostly gray track on disks larger than the preview.
    public var effectiveStorage: [StorageSegment] {
        if let storageCategories { return storageCategories }
        guard let diskInfo, diskInfo.total > 0 else { return storage }
        let previewTotal = storage.reduce(0) { $0 + $1.size }
        guard previewTotal > 0 else { return storage }
        let scale = Double(max(0, diskInfo.total - diskInfo.available)) / Double(previewTotal)
        return storage.map { StorageSegment(id: $0.id, title: $0.title, size: Int64(Double($0.size) * scale), color: $0.color) }
    }

    /// Measures the categories of the startup volume, off the main thread.
    /// Called after a scan so the Smart Scan storage bar shows real numbers.
    public func computeStorageCategories() async {
        guard let dependencies else { return }
        let home = dependencies.homeDirectory
        let index = dependencies.diskIndex
        let categories = await Task.detached {
            await StorageMeasurer.measureCategories(home: home, index: index, used: StorageMeasurer.usedSpace())
        }.value
        storageCategories = categories
    }

    /// Folder paths and labels for the storage breakdown, in display order.
    static func categoryFolders(home: URL) -> [StorageMeasurer.CategoryFolder] {
        StorageMeasurer.categoryFolders(home: home)
    }
}
