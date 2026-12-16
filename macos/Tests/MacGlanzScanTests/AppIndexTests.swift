// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import MacGlanzScan
import TestingUtilities
import XCTest

/// SPEC-007 REQ-APP-01: the apps in /Applications and ~/Applications, read from their bundles.
final class AppIndexTests: XCTestCase {
    private func index(_ fileSystem: MockFileStore, _ metadata: [String: BundleMetadata]) -> AppIndex {
        AppIndex(
            fileSystem: fileSystem, metadata: StubBundleMetadata(metadata), diskIndex: DiskIndex(fileSystem: fileSystem),
            roots: [URL(filePath: "/Applications"), URL(filePath: "/Users/test/Applications")]
        )
    }

    func testListsAppsFromEveryRootWithTheirDetails() {
        let fileSystem = MockFileStore()
        fileSystem.addFile("/Applications/Zed.app/Contents/MacOS/zed", size: 700)
        fileSystem.addFile("/Applications/Zed.app/Contents/Info.plist", size: 1)
        fileSystem.addFile("/Users/test/Applications/atlas.app/Contents/MacOS/atlas", size: 30)
        fileSystem.addFile("/Applications/readme.txt", size: 5)
        let used = Date(timeIntervalSince1970: 1_000_000)
        let index = index(fileSystem, [
            "/Applications/Zed.app": BundleMetadata(bundleID: "dev.zed.Zed", name: "Zed", version: "1.2", lastUsed: used),
            "/Users/test/Applications/atlas.app": BundleMetadata(bundleID: "com.example.atlas", name: "Atlas", version: "3")
        ])

        let apps = index.allApps()

        XCTAssertEqual(apps.map(\.name), ["Atlas", "Zed"], "sorted by name, case ignored")
        let zed = apps[1]
        XCTAssertEqual(zed.bundleID, "dev.zed.Zed")
        XCTAssertEqual(zed.version, "1.2")
        XCTAssertEqual(zed.size, 701)
        XCTAssertEqual(zed.lastUsed, used)
        XCTAssertEqual(zed.id, "/Applications/Zed.app")
    }

    func testAppsInsideAFolderAreFoundButNotAppsInsideApps() {
        let fileSystem = MockFileStore()
        fileSystem.addFile("/Applications/Utilities/Tool.app/Contents/MacOS/tool", size: 1)
        fileSystem.addFile("/Applications/Suite.app/Contents/Helpers/Helper.app/Contents/MacOS/helper", size: 1)
        let apps = index(fileSystem, [:]).allApps()
        XCTAssertEqual(apps.map(\.id), ["/Applications/Suite.app", "/Applications/Utilities/Tool.app"])
    }

    func testMissingInfoFallsBackToDefaults() {
        let fileSystem = MockFileStore()
        fileSystem.addFile("/Applications/Broken Thing.app/Contents/MacOS/x", size: 1)
        let app = index(fileSystem, [:]).allApps().first
        XCTAssertEqual(app?.name, "Broken Thing")
        XCTAssertEqual(app?.bundleID, "")
        XCTAssertEqual(app?.version, "")
        XCTAssertNil(app?.lastUsed)
    }

    func testAppleAndSystemAppsAreMarked() {
        let pages = AppInfo(bundleID: "com.apple.iWork.Pages", name: "Pages", path: URL(filePath: "/Applications/Pages.app"))
        let safari = AppInfo(bundleID: "com.apple.Safari", name: "Safari", path: URL(filePath: "/System/Applications/Safari.app"))
        let zed = AppInfo(bundleID: "dev.zed.Zed", name: "Zed", path: URL(filePath: "/Applications/Zed.app"))
        XCTAssertEqual([pages.isApple, safari.isApple, zed.isApple], [true, true, false])
        XCTAssertEqual([pages.isSystem, safari.isSystem, zed.isSystem], [false, true, false])
    }

    private struct StubLastUsed: LastUsedReading {
        let date: Date?
        init(_ date: Date? = nil) { self.date = date }
        func lastUsed(_ url: URL) -> Date? { date }
    }

    func testTheBundleReaderReadsInfoPlist() throws {
        let store = MockFileStore()
        let app = URL(filePath: "/Applications/Demo.app", directoryHint: .isDirectory)
        let info = AppInfoPlist(
            bundleIdentifier: "com.example.demo", displayName: "Demo Pro", name: "Demo", shortVersionString: "4.5"
        )
        store.addFileData("/Applications/Demo.app/Contents/Info.plist", try PropertyListEncoder().encode(info))

        let reader = BundleMetadataReader(fileSystem: store, lastUsed: StubLastUsed())
        let metadata = reader.metadata(ofBundleAt: app)

        XCTAssertEqual(metadata?.bundleID, "com.example.demo")
        XCTAssertEqual(metadata?.name, "Demo Pro", "the display name wins over CFBundleName")
        XCTAssertEqual(metadata?.version, "4.5")
        XCTAssertNil(reader.metadata(ofBundleAt: URL(filePath: "/Applications/Missing.app")))
    }

    func testTheBundleReaderFallsBackToCFBundleNameAndPassesLastUsedThrough() throws {
        let store = MockFileStore()
        let app = URL(filePath: "/Applications/Plain.app", directoryHint: .isDirectory)
        let info = AppInfoPlist(bundleIdentifier: "com.example.plain", name: "Plain")
        store.addFileData("/Applications/Plain.app/Contents/Info.plist", try PropertyListEncoder().encode(info))
        let used = Date(timeIntervalSince1970: 1_000_000)

        let metadata = BundleMetadataReader(fileSystem: store, lastUsed: StubLastUsed(used)).metadata(ofBundleAt: app)

        XCTAssertEqual(metadata?.name, "Plain")
        XCTAssertNil(metadata?.version)
        XCTAssertEqual(metadata?.lastUsed, used)
    }

    func testTheBundleReaderReturnsNilForGarbageOrNonDictionaryPlists() throws {
        let store = MockFileStore()
        store.addFileData("/Applications/Garbage.app/Contents/Info.plist", Data("not a plist".utf8))
        let arrayPlist = try PropertyListSerialization.data(fromPropertyList: ["just", "an", "array"], format: .xml, options: 0)
        store.addFileData("/Applications/Array.app/Contents/Info.plist", arrayPlist)
        let reader = BundleMetadataReader(fileSystem: store, lastUsed: StubLastUsed())

        XCTAssertNil(reader.metadata(ofBundleAt: URL(filePath: "/Applications/Garbage.app")))
        XCTAssertNil(reader.metadata(ofBundleAt: URL(filePath: "/Applications/Array.app")))
    }

    func testAnEmptyMetadataNameFallsBackToTheBundleFileName() {
        let fileSystem = MockFileStore()
        fileSystem.addFile("/Applications/Blank.app/Contents/MacOS/x", size: 1)
        let index = index(fileSystem, [
            "/Applications/Blank.app": BundleMetadata(bundleID: "com.example.blank", name: "", version: "1")
        ])

        XCTAssertEqual(index.allApps().first?.name, "Blank")
    }

    func testAnUnreadableRootListsNoApps() {
        let fileSystem = MockFileStore()
        fileSystem.addUnreadableDirectory("/Applications")
        fileSystem.addUnreadableDirectory("/Users/test/Applications")

        XCTAssertEqual(index(fileSystem, [:]).allApps(), [])
    }
}
