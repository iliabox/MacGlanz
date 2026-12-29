// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import MacGlanzCore

/// What the screens of one edition offer (SPEC-023 §4). The sandboxed App Store edition hides
/// what it cannot do; whole modules are hidden by `AppSection.visible`.
public struct EditionFeatures: Sendable {
    private let isMAS: Bool

    public init(isMAS: Bool = BuildFlavor.isMAS) {
        self.isMAS = isMAS
    }

    /// The tiles under the storage bar of Smart Scan.
    public var summarySections: [AppSection] {
        [AppSection.cleanup, .storage, .applications].filter { !isMAS || $0.existsInAppStoreEdition }
    }

    /// System junk, with browser caches and auto-clean.
    public var cleansJunk: Bool { !isMAS }

    public var hasMenuBarItem: Bool { !isMAS }

    /// Disk snapshots and Changes compare the whole home folder, which the sandbox cannot list.
    public var tracksDiskChanges: Bool { !isMAS }

    /// Removing a local copy runs `brctl`, which refuses a sandboxed process (REQ-MAS-09).
    public var evictsCloudDownloads: Bool { !isMAS }

    func offersEviction(in folder: CloudFolderReport) -> Bool { evictsCloudDownloads && folder.canEvict }

    /// The sidebar groups with a module in them; an empty heading is not shown.
    public var sidebarGroups: [SidebarGroup] {
        SidebarGroup.allCases.filter { group in AppSection.visible(isMAS: isMAS).contains { $0.group == group } }
    }

    /// The event types Activity can filter by: none of a feature this edition does not have.
    public var activityEventTypes: [AuditEventType] {
        let hidden: Set<AuditEventType> = [
            .appQuit, .recentItemsCleared, .agentDecision, .mcpToolCall,
            .snapshotSaved, .snapshotStoreCorrupt, .cloudItemEvicted
        ]
        return AuditEventType.allCases.filter { !isMAS || !hidden.contains($0) }
    }

    /// Full Disk Access does not apply to a sandboxed app: it asks for folders instead.
    public var asksForFullDiskAccess: Bool { !isMAS }

    // Texts that name what is searched: the App Store edition reads only the chosen folders.

    var storageSubtitle: String {
        isMAS
            ? loc("See what takes space: a map of your folders, large files and duplicates.")
            : loc("See what takes space: a map of your disk, large files and duplicates.")
    }

    var spaceMapTargetLabel: String { isMAS ? loc("Folder") : loc("Disk") }

    var duplicatesExplanation: String {
        isMAS
            ? loc("""
                MacGlanz compares the contents of files from 1 \
                MB in the folders you choose. Nothing is changed.
                """)
            : loc("""
                MacGlanz compares the contents of files from 1 \
                MB in your home folder, except Library. Nothing is changed.
                """)
    }

    var similarPhotosSubtitle: String {
        isMAS
            ? loc("""
                Near-identical photos in the folders you choose, except your Photos library. \
                One photo of each group always stays.
                """)
            : loc("""
                Near-identical photos in the folders below, except your Photos library. \
                One photo of each group always stays.
                """)
    }

    var cloudExplanation: String {
        isMAS
            ? loc("Shows what the cloud folders inside your chosen folders take up. Nothing is changed.")
            : loc("""
                Read-only analysis. For iCloud Drive, “Evict download” asks the system to remove only that one local \
                copy; the file stays in the cloud.
                """)
    }

    var noCloudFoldersText: String {
        isMAS ? loc("No cloud-synced folders found.") : loc("No cloud-synced folders found in your home folder.")
    }
}
