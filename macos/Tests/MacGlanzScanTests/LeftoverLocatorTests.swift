// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import MacGlanzScan
import TestingUtilities
import XCTest

/// SPEC-007 REQ-APP-02: an app's files in the exact list of standard places, only those that
/// exist, never a protected path or a link.
final class LeftoverLocatorTests: XCTestCase {
    private let app = AppInfo(bundleID: "com.example.Atlas", name: "Atlas", path: URL(filePath: "/Applications/Atlas.app"))

    private func locate(_ fileSystem: MockFileStore, _ app: AppInfo) -> [String] {
        let locator = LeftoverLocator(
            fileSystem: fileSystem, diskIndex: DiskIndex(fileSystem: fileSystem),
            homeDirectory: URL(filePath: "/Users/test", directoryHint: .isDirectory)
        )
        return locator.leftovers(for: app).map { PathMath.path(of: $0.path) }
    }

    func testALeftoverSaysWhatItTakesAndWhatRemovalFrees() {
        let fileSystem = MockFileStore()
        fileSystem.addFile("/Users/test/Library/Caches/com.example.app/blob", size: 700)
        fileSystem.setFreeableLimit("/Users/test/Library/Caches/com.example.app/blob", 40)
        let locator = LeftoverLocator(
            fileSystem: fileSystem, diskIndex: DiskIndex(fileSystem: fileSystem),
            homeDirectory: URL(filePath: "/Users/test", directoryHint: .isDirectory)
        )
        let app = AppInfo(bundleID: "com.example.app", name: "Example", path: URL(filePath: "/Applications/Example.app"))

        let found = locator.leftovers(for: app)

        XCTAssertEqual(found.map(\.size), [700])
        XCTAssertEqual(found.map(\.freeableSize), [40])
        XCTAssertEqual(found.map { $0.compared(for: app, with: []).freeableSize }, [40])
    }

    func testLeftoversReturnsOnlyExistingPathsInTheStandardPlaces() {
        let fileSystem = MockFileStore()
        let all = [
            "/Users/test/Library/Application Support/Atlas/db", "/Users/test/Library/Caches/com.example.Atlas/c",
            "/Users/test/Library/Caches/Atlas/c", "/Users/test/Library/Containers/com.example.Atlas/Data/x",
            "/Users/test/Library/Preferences/com.example.Atlas.plist", "/Users/test/Library/LaunchAgents/com.example.Atlas.plist",
            "/Users/test/Library/Logs/Atlas/log", "/Users/test/Library/Saved Application State/com.example.Atlas.savedState/w"
        ]
        for path in all { fileSystem.addFile(path, size: 10) }
        fileSystem.addFile("/Users/test/Library/Caches/com.example.Other/c", size: 10)

        XCTAssertEqual(locate(fileSystem, app), [
            "/Users/test/Library/Application Support/Atlas", "/Users/test/Library/Caches/com.example.Atlas",
            "/Users/test/Library/Caches/Atlas", "/Users/test/Library/Containers/com.example.Atlas",
            "/Users/test/Library/Preferences/com.example.Atlas.plist", "/Users/test/Library/LaunchAgents/com.example.Atlas.plist",
            "/Users/test/Library/Logs/Atlas", "/Users/test/Library/Saved Application State/com.example.Atlas.savedState"
        ])
    }

    func testEachLeftoverSaysWhetherTheBundleIDOrTheNameMatched() {
        let fileSystem = MockFileStore()
        fileSystem.addFile("/Users/test/Library/Application Support/Atlas/db", size: 1)
        fileSystem.addFile("/Users/test/Library/Caches/com.example.Atlas/c", size: 1)
        fileSystem.addFile("/Users/test/Library/Logs/Atlas/log", size: 1)
        fileSystem.addFile("/Users/test/Library/Preferences/com.example.Atlas.plist", size: 1)
        let locator = LeftoverLocator(
            fileSystem: fileSystem, diskIndex: DiskIndex(fileSystem: fileSystem), homeDirectory: URL(filePath: "/Users/test")
        )

        XCTAssertEqual(locator.leftovers(for: app).map(\.match), [.name, .bundleID, .bundleID, .name])
    }

    func testDataFiledUnderTheExactBundleIDIsFound() {
        let fileSystem = MockFileStore()
        let library = "/Users/test/Library"
        for path in [
            "\(library)/Application Support/com.example.Atlas/db", "\(library)/HTTPStorages/com.example.Atlas/httpstorages.sqlite",
            "\(library)/HTTPStorages/com.example.Atlas.binarycookies", "\(library)/WebKit/com.example.Atlas/WebsiteData/x",
            "\(library)/HTTPStorages/com.example.Atlas.helper/x", "\(library)/WebKit/com.example/x",
            "\(library)/Group Containers/ABCDE12345.com.example.Atlas/x", "\(library)/WebKit/Atlas/x"
        ] { fileSystem.addFile(path, size: 1) }

        XCTAssertEqual(locate(fileSystem, app), [
            "\(library)/Application Support/com.example.Atlas", "\(library)/HTTPStorages/com.example.Atlas",
            "\(library)/HTTPStorages/com.example.Atlas.binarycookies", "\(library)/WebKit/com.example.Atlas"
        ])
    }

    func testSizesAreCounted() {
        let fileSystem = MockFileStore()
        fileSystem.addFile("/Users/test/Library/Caches/com.example.Atlas/a", size: 10)
        fileSystem.addFile("/Users/test/Library/Caches/com.example.Atlas/b", size: 5)
        let locator = LeftoverLocator(
            fileSystem: fileSystem, diskIndex: DiskIndex(fileSystem: fileSystem), homeDirectory: URL(filePath: "/Users/test")
        )
        XCTAssertEqual(locator.leftovers(for: app).map(\.size), [15])
    }

    func testNothingExistsNothingIsReturned() {
        XCTAssertEqual(locate(MockFileStore(), app), [])
    }

    func testProtectedPathsAndLinksAreNeverLeftovers() {
        let fileSystem = MockFileStore()
        fileSystem.addFile("/Users/test/Library/Containers/com.apple.Notes/Data/x", size: 1)
        fileSystem.addSymbolicLink("/Users/test/Library/Preferences/com.apple.Notes.plist")
        fileSystem.addSymbolicLink("/Users/test/Library/Preferences/com.example.Atlas.plist")
        let notes = AppInfo(bundleID: "com.apple.Notes", name: "Notes", path: URL(filePath: "/System/Applications/Notes.app"))

        XCTAssertEqual(locate(fileSystem, notes), [])
        XCTAssertEqual(locate(fileSystem, app), [])
    }

    func testUnsafeOrMissingNamesAndIdsAreNotUsed() {
        let fileSystem = MockFileStore()
        fileSystem.addFile("/Users/test/Library/Application Support/x", size: 1)
        fileSystem.addFile("/Users/test/Library/Caches/y", size: 1)
        fileSystem.addFile("/Users/test/Library/Logs/z", size: 1)
        let noID = AppInfo(bundleID: "", name: "", path: URL(filePath: "/Applications/.app"))
        let dots = AppInfo(bundleID: "..", name: "../..", path: URL(filePath: "/Applications/Evil.app"))

        XCTAssertEqual(locate(fileSystem, noID), [])
        XCTAssertEqual(locate(fileSystem, dots), [])
    }

    func testTheSameFolderIsListedOnce() {
        let fileSystem = MockFileStore()
        fileSystem.addFile("/Users/test/Library/Caches/same/c", size: 1)
        let same = AppInfo(bundleID: "same", name: "same", path: URL(filePath: "/Applications/same.app"))
        XCTAssertEqual(locate(fileSystem, same), ["/Users/test/Library/Caches/same"])
    }
}
