// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import XCTest

/// A walk's text answers must be the ones `ProtectedPaths` and `PathMath` give about the URL.
/// The paths are made up, so nothing on this disk changes what they mean.
final class WalkLocationTests: XCTestCase {
    private let home = URL(filePath: "/Users/test", directoryHint: .isDirectory)

    private func walked(from root: String, _ names: [String]) -> WalkLocation {
        var url = URL(filePath: root, directoryHint: .isDirectory)
        var location = WalkLocation(root: url)
        for name in names {
            url.append(component: name, directoryHint: .isDirectory)
            location = location.entry(url)
        }
        return location
    }

    func testEveryEntryGetsTheAnswersOfItsURL() {
        let checker = ProtectedPaths.Checker(homeDirectory: home)
        let walks: [(String, [String])] = [
            ("/Users/test", ["Library", "Keychains", "login"]),
            ("/Users/test", ["LIBRARY", "Containers", "com.apple.mail", "Data"]),
            ("/Users/test", ["Library", "Containers", "com.example", "Data"]),
            ("/Users/test", ["Library", "Group Containers", "group.com.apple.notes"]),
            ("/Users/test", ["Library", "Application Support", "AddressBook"]),
            ("/Users/test", ["Library", "Caches", "App"]),
            ("/Users/test", [".ssh", "id"]),
            ("/Users/test", ["Documents"]),
            ("/", ["Users", "test", "Library"]),
            ("/", ["usr", "lib"]),
            ("/", ["private", "nothing", "here"]),
            ("/", ["Applications"])
        ]
        for (root, names) in walks {
            var url = URL(filePath: root, directoryHint: .isDirectory)
            var location = WalkLocation(root: url)
            for name in names {
                url.append(component: name, directoryHint: .isDirectory)
                location = location.entry(url)
                let path = url.path(percentEncoded: false)
                XCTAssertEqual(location.path, PathMath.path(of: url), path)
                XCTAssertEqual(checker.isProtected(location), ProtectedPaths.isProtected(url, homeDirectory: home), path)
                XCTAssertEqual(checker.canEnter(location), ProtectedPaths.canEnter(url, homeDirectory: home), path)
            }
        }
    }

    /// `/tmp` and `/var` are other names of folders in `/private`, deep below them too.
    func testSystemAliasesKeepBothSpellingsDownTheWalk() {
        let checker = ProtectedPaths.Checker(homeDirectory: home)

        XCTAssertFalse(checker.canEnter(walked(from: "/etc", ["deep", "file"])))
        XCTAssertTrue(checker.canEnter(walked(from: "/tmp", ["deep", "file"])))
    }

    func testARelativeRootStaysProtected() throws {
        let checker = ProtectedPaths.Checker(homeDirectory: home)
        let root = try XCTUnwrap(URL(string: "relative/folder"))

        XCTAssertTrue(checker.isProtected(WalkLocation(root: root)))
        XCTAssertFalse(checker.canEnter(WalkLocation(root: root)))
    }

    func testTextPathsAnswerTheTrashAndIgnoreQuestions() {
        let ignore = IgnoreList(paths: [URL(filePath: "/Users/test/Keep")])

        XCTAssertTrue(ignore.isIgnored(standardizedPath: "/Users/test/keep/file"))
        XCTAssertFalse(ignore.isIgnored(standardizedPath: "/Users/test/keeper"))
        XCTAssertTrue(PathMath.isInTrash(standardizedPath: "/Users/test/.Trash/a"))
        XCTAssertTrue(PathMath.isInTrash(standardizedPath: "/Volumes/x/.Trashes"))
        XCTAssertFalse(PathMath.isInTrash(standardizedPath: "/Users/test/.Trash-old/a"))
    }
}
