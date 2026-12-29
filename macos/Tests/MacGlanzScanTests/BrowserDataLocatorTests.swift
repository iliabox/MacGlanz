// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import MacGlanzScan
import TestingUtilities
import XCTest

/// SPEC-009 REQ-PRV-01: for each installed browser, its cache, history and
/// cookies as exact files that exist. Apple containers stay protected; Firefox's history shares a
/// file with its bookmarks, so it is not offered. Tests use an in-memory file system only.
final class BrowserDataLocatorTests: XCTestCase {
    private static let home = URL(filePath: "/Users/test", directoryHint: .isDirectory)
    private static let allBrowsers: Set<String> = ["com.apple.Safari", "com.google.Chrome", "org.mozilla.firefox", "com.microsoft.edgemac"]

    private func data(_ fileSystem: MockFileStore, installed: Set<String> = allBrowsers) -> [BrowserData] {
        BrowserDataLocator(
            fileSystem: fileSystem, diskIndex: DiskIndex(fileSystem: fileSystem), installed: StubInstalledApps(installed),
            homeDirectory: Self.home
        ).browserData()
    }

    private func paths(_ data: [BrowserData], _ browser: Browser, _ kind: BrowserDataKind) -> [String] {
        data.first { $0.browser == browser }?.items.first { $0.kind == kind }?.files.map { PathMath.path(of: $0.path) } ?? []
    }

    func testChromeCacheHistoryAndCookiesInEveryProfile() {
        let fileSystem = MockFileStore()
        let chrome = "/Users/test/Library/Application Support/Google/Chrome"
        fileSystem.addFile("/Users/test/Library/Caches/Google/Chrome/Default/Cache/data_0", size: 100)
        fileSystem.addFile("\(chrome)/Default/History", size: 40)
        fileSystem.addFile("\(chrome)/Default/History-journal", size: 2)
        fileSystem.addFile("\(chrome)/Default/Cookies", size: 30)
        fileSystem.addFile("\(chrome)/Default/Bookmarks", size: 9)
        fileSystem.addFile("\(chrome)/Profile 1/History", size: 20)
        fileSystem.addFile("\(chrome)/Profile 1/Network/Cookies", size: 10)

        let data = data(fileSystem)

        XCTAssertEqual(paths(data, .chrome, .cache), ["/Users/test/Library/Caches/Google/Chrome"])
        XCTAssertEqual(paths(data, .chrome, .history), [
            "\(chrome)/Default/History", "\(chrome)/Default/History-journal", "\(chrome)/Profile 1/History"
        ])
        XCTAssertEqual(paths(data, .chrome, .cookies), ["\(chrome)/Default/Cookies", "\(chrome)/Profile 1/Network/Cookies"])
        let history = data.first { $0.browser == .chrome }?.items.first { $0.kind == .history }
        XCTAssertEqual(history?.size, 62, "bookmarks are never part of it")
    }

    func testSharedFilesArePromisedOnlyInPart() throws {
        let fileSystem = MockFileStore()
        let cache = "/Users/test/Library/Caches/Google/Chrome"
        fileSystem.addFile(cache + "/blob", size: 900)
        fileSystem.setFreeableLimit(cache + "/blob", 90)

        let item = try XCTUnwrap(data(fileSystem, installed: ["com.google.Chrome"]).first?.items.first)

        XCTAssertEqual(item.size, 900)
        XCTAssertEqual(item.freeableSize, 90)
    }

    func testOnlyInstalledBrowsersAreListed() {
        let fileSystem = MockFileStore()
        fileSystem.addFile("/Users/test/Library/Caches/Google/Chrome/x", size: 1)
        fileSystem.addFile("/Users/test/Library/Caches/Microsoft Edge/x", size: 1)

        XCTAssertEqual(data(fileSystem, installed: ["com.microsoft.edgemac"]).map(\.browser), [.edge])
    }

    func testSafariHistoryOutsideItsProtectedContainer() {
        let fileSystem = MockFileStore()
        fileSystem.addFile("/Users/test/Library/Caches/com.apple.Safari/Cache.db", size: 50)
        fileSystem.addFile("/Users/test/Library/Safari/History.db", size: 70)
        fileSystem.addFile("/Users/test/Library/Safari/History.db-wal", size: 7)
        fileSystem.addFile("/Users/test/Library/Safari/Bookmarks.plist", size: 5)
        fileSystem.addFile("/Users/test/Library/Containers/com.apple.Safari/Data/Library/Cookies/Cookies.binarycookies", size: 3)

        let data = data(fileSystem, installed: ["com.apple.Safari"])

        XCTAssertEqual(paths(data, .safari, .cache), ["/Users/test/Library/Caches/com.apple.Safari"])
        XCTAssertEqual(
            paths(data, .safari, .history), ["/Users/test/Library/Safari/History.db", "/Users/test/Library/Safari/History.db-wal"]
        )
        XCTAssertEqual(paths(data, .safari, .cookies), [], "cookies live in Safari's protected Apple container")
    }

    func testSafariHistoryWithoutFullDiskAccessSaysSo() {
        let fileSystem = MockFileStore()
        fileSystem.addUnreadableDirectory("/Users/test/Library/Safari")

        let history = data(fileSystem, installed: ["com.apple.Safari"]).first?.items.first { $0.kind == .history }

        XCTAssertEqual(history?.needsFullDiskAccess, true)
        XCTAssertEqual(history?.files, [])
    }

    func testFirefoxCacheAndCookiesButNotItsHistory() {
        let fileSystem = MockFileStore()
        let profiles = "/Users/test/Library/Application Support/Firefox/Profiles"
        fileSystem.addFile("/Users/test/Library/Caches/Firefox/Profiles/abc.default/cache2/x", size: 10)
        fileSystem.addFile("\(profiles)/abc.default/cookies.sqlite", size: 4)
        fileSystem.addFile("\(profiles)/abc.default/cookies.sqlite-wal", size: 1)
        fileSystem.addFile("\(profiles)/abc.default/places.sqlite", size: 90)

        let data = data(fileSystem, installed: ["org.mozilla.firefox"])

        XCTAssertEqual(paths(data, .firefox, .cache), ["/Users/test/Library/Caches/Firefox"])
        XCTAssertEqual(
            paths(data, .firefox, .cookies), ["\(profiles)/abc.default/cookies.sqlite", "\(profiles)/abc.default/cookies.sqlite-wal"]
        )
        XCTAssertNil(data.first?.items.first { $0.kind == .history }, "places.sqlite also holds the bookmarks")
    }

    func testLinksAreNeverListed() {
        let fileSystem = MockFileStore()
        fileSystem.addSymbolicLink("/Users/test/Library/Caches/Google/Chrome")
        XCTAssertEqual(paths(data(fileSystem), .chrome, .cache), [])
    }
}
