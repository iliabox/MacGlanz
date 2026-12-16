// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import SwiftUI

/// Sample data that fills the screens until the real scanners exist.
/// Everything here is made up; it is replaced module by module as specs are implemented.
public enum PreviewData {
    public static let capacity: Int64 = 512 * .gigabyte

    public static let junk: [JunkCategory] = [
        JunkCategory(id: "user-caches", title: loc("User Caches"),
                     detail: loc("Temporary app data in ~/Library/Caches"), size: 4_200 * .megabyte, tint: .blue),
        JunkCategory(id: "developer", title: loc("Developer Data"),
                     detail: loc("DerivedData, old simulators and build archives"), size: 6_800 * .megabyte, tint: .orange),
        JunkCategory(id: "updates", title: loc("Leftover Updates"),
                     detail: loc("Downloaded installers that are no longer needed"), size: 3_400 * .megabyte, tint: .teal),
        JunkCategory(id: "trash", title: loc("Trash"),
                     detail: loc("Files already moved to the Trash"), size: 2_300 * .megabyte, tint: .yellow),
        JunkCategory(id: "logs", title: loc("System Logs"),
                     detail: loc("Crash reports and diagnostic logs"), size: 1_100 * .megabyte, tint: .pink),
        JunkCategory(id: "mail", title: loc("Mail Attachments"),
                     detail: loc("Local copies of downloaded attachments"), size: 820 * .megabyte, tint: .blue,
                     selectedByDefault: false)
    ]

    public static let files: [LargeFile] = [
        LargeFile(id: "installer", name: "macOS Installer.dmg", location: "~/Downloads", kind: loc("Disk Image"),
                  symbol: "externaldrive", modifiedAt: daysAgo(730), size: 13_100 * .megabyte, isOld: true),
        LargeFile(id: "holiday", name: "Holiday 4K.mov", location: "~/Movies", kind: loc("Video"),
                  symbol: "film", modifiedAt: daysAgo(420), size: 12_400 * .megabyte, isOld: true),
        LargeFile(id: "photos", name: "Photo Archive 2021.zip", location: "~/Documents/Archive", kind: loc("Archive"),
                  symbol: "doc.zipper", modifiedAt: daysAgo(1_095), size: 6_700 * .megabyte, isOld: true),
        LargeFile(id: "vm", name: "Virtual Machine.vmdk", location: "~/VMs", kind: loc("VM Disk"),
                  symbol: "shippingbox", modifiedAt: daysAgo(240), size: 4_600 * .megabyte, isOld: false),
        LargeFile(id: "psd", name: "Project_final_v7.psd", location: "~/Desktop", kind: loc("Image"),
                  symbol: "photo", modifiedAt: daysAgo(5), size: 2_900 * .megabyte, isOld: false),
        LargeFile(id: "meetings", name: "Meeting Recordings", location: "~/Documents", kind: loc("Folder"),
                  symbol: "folder", modifiedAt: daysAgo(370), size: 1_300 * .megabyte, isOld: true),
        LargeFile(id: "phone", name: "Phone Backup.zip", location: "~/Downloads", kind: loc("Archive"),
                  symbol: "doc.zipper", modifiedAt: daysAgo(740), size: 900 * .megabyte, isOld: true),
        LargeFile(id: "podcast", name: "Podcast raw tracks.wav", location: "~/Music", kind: loc("Audio"),
                  symbol: "waveform", modifiedAt: daysAgo(42), size: 620 * .megabyte, isOld: false)
    ]

    public static let apps: [InstalledApp] = [
        InstalledApp(id: "atlas", name: "Atlas Maps Pro", version: "2.0.1", size: 4_800 * .megabyte,
                     lastUsed: daysAgo(210), isUnused: true, tint: .teal),
        InstalledApp(id: "lumen", name: "Lumen Photo", version: "4.2", size: 3_100 * .megabyte,
                     lastUsed: daysAgo(3), isUnused: false, tint: .blue),
        InstalledApp(id: "forge", name: "Pixel Forge", version: "1.9", size: 2_600 * .megabyte,
                     lastUsed: daysAgo(150), isUnused: true, tint: .pink),
        InstalledApp(id: "drift", name: "Driftwood Music", version: "3.3", size: 1_400 * .megabyte,
                     lastUsed: daysAgo(1), isUnused: false, tint: .orange),
        InstalledApp(id: "quill", name: "Quill Writer", version: "6.0", size: 740 * .megabyte,
                     lastUsed: daysAgo(120), isUnused: true, tint: .purple),
        InstalledApp(id: "north", name: "Northwind Notes", version: "2.7", size: 310 * .megabyte,
                     lastUsed: daysAgo(0), isUnused: false, tint: .yellow)
    ]

    public static let storage: [StorageSegment] = [
        StorageSegment(id: "apps", title: loc("Applications"), size: 96 * .gigabyte, color: .blue),
        StorageSegment(id: "documents", title: loc("Documents"), size: 118 * .gigabyte, color: .orange),
        StorageSegment(id: "photos", title: loc("Photos"), size: 74 * .gigabyte, color: .teal),
        StorageSegment(id: "system", title: loc("System Data"), size: 105 * .gigabyte, color: .yellow),
        StorageSegment(id: "junk", title: loc("Junk"), size: 18_620 * .megabyte, color: .pink)
    ]

    private static func daysAgo(_ days: Double) -> Date {
        Date.now.addingTimeInterval(-days * 86_400)
    }
}
