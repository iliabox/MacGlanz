// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import MacGlanzScan
import TestingUtilities
import XCTest

/// SPEC-007 REQ-APP-05, read only: launch agents from their plists in a mock file system.
final class LaunchAgentListTests: XCTestCase {
    private let user = URL(filePath: "/folders/user", directoryHint: .isDirectory)
    private let shared = URL(filePath: "/folders/shared", directoryHint: .isDirectory)

    private func write(_ plist: LaunchAgentPlist, _ name: String, in folder: URL, store: MockFileStore) throws {
        let data = try PropertyListEncoder().encode(plist)
        store.addFileData(PathMath.path(of: folder.appending(component: name)), data)
    }

    private func list(_ store: MockFileStore) -> [LoginItem] {
        LaunchAgentList(folders: [
            LaunchAgentFolder(url: user, scope: .currentUser), LaunchAgentFolder(url: shared, scope: .allUsers)
        ], fileSystem: store).loginItems()
    }

    func testReadsLabelProgramAndWhetherItStartsAtLogin() throws {
        let store = MockFileStore()
        try write(LaunchAgentPlist(
            label: "com.example.sync", programArguments: ["/usr/local/bin/sync", "--daemon"], runAtLoad: true
        ), "com.example.sync.plist", in: user, store: store)
        try write(LaunchAgentPlist(label: "com.example.update", program: "/opt/update", keepAlive: .conditions),
                  "com.example.update.plist", in: shared, store: store)
        try write(LaunchAgentPlist(label: "com.example.manual", program: "/opt/manual"),
                  "com.example.manual.plist", in: user, store: store)
        try write(LaunchAgentPlist(label: "com.example.off", program: "/opt/off", runAtLoad: true, disabled: true),
                  "com.example.off.plist", in: user, store: store)

        let items = list(store)

        XCTAssertEqual(items.map(\.label), ["com.example.manual", "com.example.off", "com.example.sync", "com.example.update"])
        let byLabel = Dictionary(uniqueKeysWithValues: items.map { ($0.label, $0) })
        XCTAssertEqual(byLabel["com.example.sync"]?.program, "/usr/local/bin/sync")
        XCTAssertEqual(byLabel["com.example.sync"]?.startsAtLogin, true)
        XCTAssertEqual(byLabel["com.example.sync"]?.scope, .currentUser)
        XCTAssertEqual(byLabel["com.example.update"]?.startsAtLogin, true, "kept alive means started")
        XCTAssertEqual(byLabel["com.example.update"]?.scope, .allUsers)
        XCTAssertEqual(byLabel["com.example.manual"]?.startsAtLogin, false)
        XCTAssertEqual(byLabel["com.example.off"]?.startsAtLogin, false, "disabled in its plist")
        XCTAssertEqual(byLabel["com.example.sync"]?.plist.lastPathComponent, "com.example.sync.plist")
    }

    func testBrokenFilesOtherFilesAndMissingFoldersAreSkipped() throws {
        let store = MockFileStore()
        store.addFileData("/folders/user/broken.plist", Data("not a plist".utf8))
        store.addFileData("/folders/user/notes.txt", Data("x".utf8))
        try write(LaunchAgentPlist(program: "/opt/nolabel"), "nolabel.plist", in: user, store: store)
        // The shared folder does not exist at all.

        let items = list(store)

        XCTAssertEqual(items.map(\.label), ["nolabel"], "a missing Label falls back to the file name")
        XCTAssertEqual(items.first?.program, "/opt/nolabel")
    }

    func testKeepAliveDecodesBoolConditionsAndAnythingElseAsFalse() throws {
        func decode(_ value: some Encodable) throws -> LaunchAgentPlist.KeepAlive {
            let data = try PropertyListEncoder().encode(["v": value])
            let wrapper = try PropertyListDecoder().decode([String: LaunchAgentPlist.KeepAlive].self, from: data)
            return try XCTUnwrap(wrapper["v"])
        }

        XCTAssertEqual(try decode(true), .bool(true))
        XCTAssertEqual(try decode(["SuccessfulExit": false]), .conditions, "a dictionary means conditions")
        XCTAssertTrue(LaunchAgentPlist.KeepAlive.conditions.isActive)
        XCTAssertEqual(try decode("yes"), .bool(false), "anything else decodes as false")
        XCTAssertFalse(try decode("yes").isActive)
    }
}
