// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import Observation
import SwiftUI

/// How full the startup disk is: the bar and numbers of Smart Scan and the sidebar.
@MainActor
@Observable
public final class DiskUsageModel {
    struct Dependencies {
        let health: any HealthChecking
        let diskIndex: any DiskIndexing
        let homeDirectory: URL
    }

    /// Sample segments of previews and tests; empty in the real app.
    public let storage: [StorageSegment]
    public let capacity: Int64
    /// Real startup-disk reading; nil until read or in previews.
    public internal(set) var diskInfo: DiskCapacity?
    /// Real per-category sizes measured after a scan; nil until then.
    public internal(set) var storageCategories: [StorageSegment]?
    /// A second scan can start before the walk of the first one ends.
    private var measurements = 0
    /// True while the categories are walked, which takes minutes on a full or busy disk.
    public var isMeasuringStorage: Bool { measurements > 0 }
    private let dependencies: Dependencies?

    init(storage: [StorageSegment], capacity: Int64, _ dependencies: Dependencies?) {
        self.storage = storage
        self.capacity = capacity
        self.dependencies = dependencies
    }

    /// False while there is nothing to show: the real app before the disk was read.
    public var isKnown: Bool { diskCapacity > 0 }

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

    /// The storage segments to show: real categories after a scan. Before it only the used space
    /// is known, so it is one segment; no category is shown that was not measured.
    public var effectiveStorage: [StorageSegment] {
        if let storageCategories { return storageCategories }
        guard diskInfo != nil else { return storage }
        return [StorageSegment(id: "used", title: loc("Used"), size: usedSpace, color: .blue)]
    }

    /// Measures the categories of the startup volume, off the main thread.
    /// Called after a scan so the Smart Scan storage bar shows real numbers.
    public func computeStorageCategories() async {
        guard let dependencies else { return }
        let home = dependencies.homeDirectory
        let index = dependencies.diskIndex
        measurements += 1
        defer { measurements -= 1 }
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
