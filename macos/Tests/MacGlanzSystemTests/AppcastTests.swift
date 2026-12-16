// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import TestingUtilities
@testable import MacGlanzSystem
import XCTest

/// The Sparkle appcast reader (SPEC-007): RSS items with `sparkle:` fields, either as element
/// text or as enclosure attributes. Pure parsing — fixture XML only, no network.
final class AppcastTests: XCTestCase {
    private func feed(_ items: String) -> Data {
        let xml = """
        <?xml version="1.0"?>
        <rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
        <channel><title>App</title>\(items)</channel></rss>
        """
        return Data(xml.utf8)
    }

    func testItemsReadSparkleFieldsFromElementText() throws {
        let data = feed("""
        <item><title>2.0</title>
          <sparkle:version>300</sparkle:version>
          <sparkle:shortVersionString>2.0</sparkle:shortVersionString>
          <sparkle:channel>beta</sparkle:channel>
          <sparkle:minimumSystemVersion>26.0</sparkle:minimumSystemVersion>
        </item>
        """)

        let items = try Appcast.items(in: data)

        XCTAssertEqual(items, [AppcastItem(
            build: "300", version: "2.0", channel: "beta", minimumSystemVersion: "26.0"
        )])
    }

    func testEnclosureAttributesFillWhatTheElementsDidNot() throws {
        let data = feed("""
        <item><title>x</title>
          <enclosure url="https://example.com/a.zip" sparkle:version="310" sparkle:shortVersionString="2.1" length="9"/>
        </item>
        <item><title>y</title>
          <sparkle:version>320</sparkle:version>
          <enclosure url="https://example.com/b.zip" sparkle:version="999" sparkle:shortVersionString="9.9" length="9"/>
        </item>
        """)

        let items = try Appcast.items(in: data)

        XCTAssertEqual(items.map(\.build), ["310", "320"], "an element wins over the enclosure attribute")
        XCTAssertEqual(items.map(\.version), ["2.1", "9.9"])
        XCTAssertNil(items[0].channel)
        XCTAssertNil(items[1].minimumSystemVersion)
    }

    func testAnEmptyChannelHasNoItems() throws {
        XCTAssertEqual(try Appcast.items(in: feed("")), [])
    }

    func testMalformedXMLThrowsUnreadable() {
        XCTAssertThrowsError(try Appcast.items(in: Data("<rss><channel><item>".utf8))) { error in
            XCTAssertTrue(error is Appcast.Unreadable)
        }
    }

    func testInfoPlistFeedReaderReadsTheFeedAndFallsBackForNameAndVersion() throws {
        let store = MockFileStore()
        let app = URL(filePath: "/Applications/Demo.app", directoryHint: .isDirectory)
        let info = AppInfoPlist(name: "DemoName", build: "410", feedURL: "https://example.com/demo.xml")
        store.addFileData("/Applications/Demo.app/Contents/Info.plist", try PropertyListEncoder().encode(info))

        let feed = try XCTUnwrap(InfoPlistFeedReader(fileSystem: store).feed(ofBundleAt: app))

        XCTAssertEqual(feed.url, URL(string: "https://example.com/demo.xml"))
        XCTAssertEqual(feed.name, "DemoName", "CFBundleName when there is no display name")
        XCTAssertEqual(feed.version, "410", "the build stands in for a missing short version")
        XCTAssertEqual(feed.build, "410")
    }

    func testInfoPlistFeedReaderNeedsAPlistWithFeedURLAndBuild() throws {
        let store = MockFileStore()
        let reader = InfoPlistFeedReader(fileSystem: store)
        let app = URL(filePath: "/Applications/Broken.app", directoryHint: .isDirectory)

        XCTAssertNil(reader.feed(ofBundleAt: app), "no plist at all")
        store.addFileData("/Applications/Broken.app/Contents/Info.plist", Data("garbage".utf8))
        XCTAssertNil(reader.feed(ofBundleAt: app), "not a plist")

        store.addFileData("/Applications/Broken.app/Contents/Info.plist",
                          try PropertyListEncoder().encode(AppInfoPlist(build: "1")))
        XCTAssertNil(reader.feed(ofBundleAt: app), "no SUFeedURL")

        store.addFileData("/Applications/Broken.app/Contents/Info.plist",
                          try PropertyListEncoder().encode(AppInfoPlist(feedURL: "https://example.com/x.xml")))
        XCTAssertNil(reader.feed(ofBundleAt: app), "no CFBundleVersion")

        store.addFileData("/Applications/Broken.app/Contents/Info.plist",
                          try PropertyListEncoder().encode(AppInfoPlist(build: "7", feedURL: "https://example.com/x.xml")))
        XCTAssertEqual(reader.feed(ofBundleAt: app)?.name, "Broken", "the bundle file name as last resort")
    }
}
