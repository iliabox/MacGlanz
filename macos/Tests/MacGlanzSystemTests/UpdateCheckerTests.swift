// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import MacGlanzSystem
import Synchronization
import TestingUtilities
import XCTest

/// SPEC-007 REQ-APP-06 with owner decision 5A: on request only, each app's own Sparkle feed
/// (SUFeedURL) is read over HTTPS and a newer version is reported. Nothing is downloaded or
/// installed. Tests use fake feeds; nothing touches the network.
final class UpdateCheckerTests: XCTestCase {
    private final class FakeFetcher: FeedFetching {
        private let feeds: [URL: Data]
        private let asked = Mutex<[URL]>([])

        init(_ feeds: [URL: String]) {
            self.feeds = feeds.mapValues { Data($0.utf8) }
        }

        var requested: [URL] { asked.withLock { $0 } }

        func data(from url: URL) async throws -> Data {
            asked.withLock { $0.append(url) }
            guard let data = feeds[url] else { throw URLError(.cannotConnectToHost) }
            return data
        }
    }

    private struct FakeFeeds: UpdateFeedReading {
        let feeds: [URL: UpdateFeed]
        func feed(ofBundleAt url: URL) -> UpdateFeed? { feeds[url] }
    }

    private static let atlas = URL(filePath: "/Applications/Atlas.app")
    private static let lumen = URL(filePath: "/Applications/Lumen.app")
    private static let atlasFeed = URL(string: "https://example.com/atlas.xml")
    private static let lumenFeed = URL(string: "http://example.com/lumen.xml")

    private static func appcast(_ items: String) -> String {
        """
        <?xml version="1.0"?>
        <rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
        <channel><title>Atlas</title>\(items)</channel></rss>
        """
    }

    private static func item(build: String, version: String, extra: String = "") -> String {
        """
        <item><title>\(version)</title>\(extra)
        <enclosure url="https://example.com/Atlas.zip" sparkle:version="\(build)" sparkle:shortVersionString="\(version)" length="1"/>
        </item>
        """
    }

    private func checker(feed: String, installedBuild: String = "200", system: String = "26.2") throws -> (UpdateChecker, FakeFetcher) {
        let url = try XCTUnwrap(Self.atlasFeed)
        let fetcher = FakeFetcher([url: feed])
        let feeds = FakeFeeds(feeds: [
            Self.atlas: UpdateFeed(name: "Atlas", url: url, version: "2.0", build: installedBuild)
        ])
        return (UpdateChecker(feeds: feeds, fetcher: fetcher, systemVersion: system), fetcher)
    }

    func testANewerBuildInTheFeedIsReported() async throws {
        let feed = Self.appcast(Self.item(build: "210", version: "2.1") + Self.item(build: "190", version: "1.9"))
        let (checker, _) = try checker(feed: feed)

        let result = await checker.check(appsAt: [Self.atlas])

        XCTAssertEqual(result.updates, [AppUpdate(appPath: Self.atlas, name: "Atlas", installedVersion: "2.0", newVersion: "2.1")])
        XCTAssertEqual(result.checked, 1)
        XCTAssertEqual(result.failed, 0)
    }

    func testTheSameOrAnOlderBuildIsNoUpdate() async throws {
        let (checker, _) = try checker(feed: Self.appcast(Self.item(build: "200", version: "2.0")))
        let result = await checker.check(appsAt: [Self.atlas])
        XCTAssertEqual(result.updates, [])
        XCTAssertEqual(result.checked, 1)
    }

    func testBetaChannelsAndVersionsForANewerMacOSAreSkipped() async throws {
        let feed = Self.appcast(
            Self.item(build: "300", version: "3.0 beta", extra: "<sparkle:channel>beta</sparkle:channel>")
                + Self.item(build: "250", version: "2.5", extra: "<sparkle:minimumSystemVersion>27.0</sparkle:minimumSystemVersion>")
                + Self.item(build: "220", version: "2.2", extra: "<sparkle:minimumSystemVersion>14.0</sparkle:minimumSystemVersion>")
        )
        let (checker, _) = try checker(feed: feed)

        let result = await checker.check(appsAt: [Self.atlas])

        XCTAssertEqual(result.updates.map(\.newVersion), ["2.2"])
    }

    func testOnlyHTTPSFeedsAreRead() async throws {
        let fetcher = FakeFetcher([:])
        let feeds = FakeFeeds(feeds: [
            Self.lumen: UpdateFeed(name: "Lumen", url: try XCTUnwrap(Self.lumenFeed), version: "1", build: "1")
        ])

        let result = await UpdateChecker(feeds: feeds, fetcher: fetcher, systemVersion: "26.2").check(appsAt: [Self.lumen, Self.atlas])

        XCTAssertEqual(fetcher.requested, [], "an http feed and an app without a feed are not fetched")
        XCTAssertEqual(result.checked, 0)
    }

    func testAFeedThatCannotBeReadCountsAsFailed() async throws {
        let (checker, _) = try checker(feed: "not xml")
        let result = await checker.check(appsAt: [Self.atlas])
        XCTAssertEqual(result.updates, [])
        XCTAssertEqual(result.failed, 1)
    }

    func testVersionsCompareByNumbers() {
        XCTAssertTrue(BuildVersion.isNewer("1.10", than: "1.9"))
        XCTAssertTrue(BuildVersion.isNewer("2.0.1", than: "2.0"))
        XCTAssertFalse(BuildVersion.isNewer("2.0.0", than: "2.0"))
        XCTAssertFalse(BuildVersion.isNewer("abc", than: "1"))
    }

    func testTheFeedIsReadFromInfoPlist() throws {
        let store = MockFileStore()
        let bundle = URL(filePath: "/Applications/Atlas.app", directoryHint: .isDirectory)
        let plist = AppInfoPlist(name: "Atlas", shortVersionString: "2.0", build: "200",
                                 feedURL: "https://example.com/atlas.xml")
        store.addFileData("/Applications/Atlas.app/Contents/Info.plist", try PropertyListEncoder().encode(plist))

        let feed = InfoPlistFeedReader(fileSystem: store).feed(ofBundleAt: bundle)

        XCTAssertEqual(feed, UpdateFeed(name: "Atlas", url: try XCTUnwrap(Self.atlasFeed), version: "2.0", build: "200"))
    }
}
