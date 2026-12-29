// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import XCTest

final class PathMathTests: XCTestCase {
    private let home = URL(filePath: "/Users/test", directoryHint: .isDirectory)

    func testPathsInsideTheHomeFolderAreShownWithTilde() {
        let url = URL(filePath: "/Users/test/Library/Caches/app")
        XCTAssertEqual(PathMath.abbreviatingHome(url, homeDirectory: home), "~/Library/Caches/app")
        XCTAssertEqual(PathMath.abbreviatingHome(home, homeDirectory: home), "~")
    }

    func testPathsOutsideTheHomeFolderStayAbsolute() {
        XCTAssertEqual(PathMath.abbreviatingHome(URL(filePath: "/Library/Logs/x"), homeDirectory: home), "/Library/Logs/x")
        XCTAssertEqual(PathMath.abbreviatingHome(URL(filePath: "/Users/tester/a"), homeDirectory: home), "/Users/tester/a")
    }

    func testTheEntryOfAFolderGetsItsPathWithoutADoubleSlash() {
        XCTAssertEqual(PathMath.path(appending: "Volumes", to: "/"), "/Volumes")
        XCTAssertEqual(PathMath.path(appending: "file", to: "/Users/me"), "/Users/me/file")
    }

    func testHasUnexpectedSymlinkAllowsPrivateAliases() throws {
        XCTAssertFalse(PathMath.hasUnexpectedSymlink(URL(filePath: "/tmp/anything")), "/tmp is a system alias")
        XCTAssertFalse(PathMath.hasUnexpectedSymlink(URL(filePath: "/var/folders/xx")))
        XCTAssertFalse(PathMath.hasUnexpectedSymlink(URL(filePath: "/Users/nobody/missing/file")), "nothing there is no link")

        let base = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: base.appending(path: "real"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }
        try FileManager.default.createSymbolicLink(at: base.appending(path: "link"), withDestinationURL: base.appending(path: "real"))

        XCTAssertFalse(PathMath.hasUnexpectedSymlink(base.appending(path: "real")))
        XCTAssertTrue(PathMath.hasUnexpectedSymlink(base.appending(path: "link")), "the folder itself")
        XCTAssertTrue(PathMath.hasUnexpectedSymlink(base.appending(path: "link/inside")), "a folder above")
    }

    func testMagicPrefixesAreTakenOff() {
        for (spelled, plain) in [
            ("/.nofollow/Users/x", "/Users/x"), ("/.NOFOLLOW/Users/x", "/Users/x"), ("/.resolve/1/Users/x", "/Users/x"),
            ("/.resolve/4/.nofollow/Users/x", "/Users/x"), ("/.nofollow", "/"), ("/.resolve/1", "/"),
            ("/.resolve/name/x", "/.resolve/name/x"), ("/.resolve", "/.resolve"), ("/.nofollowing/x", "/.nofollowing/x"),
            ("/Users/x/.nofollow/y", "/Users/x/.nofollow/y")
        ] {
            XCTAssertEqual(PathMath.withoutMagicPrefix(spelled), plain, spelled)
        }
    }

    func testALinkBehindAMagicPrefixIsStillSeen() throws {
        let base = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: base.appending(path: "real"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }
        try FileManager.default.createSymbolicLink(at: base.appending(path: "link"), withDestinationURL: base.appending(path: "real"))
        let spelled = "/.resolve/4" + base.appending(path: "link/inside").path(percentEncoded: false)

        XCTAssertTrue(PathMath.hasUnexpectedSymlink(URL(filePath: spelled)))
    }
}
