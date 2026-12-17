// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import MacGlanzScan
import TestingUtilities
import XCTest

/// SPEC-007 REQ-APP-04 (owner decision 8A): files in the bundle-id places of ~/Library whose
/// bundle id belongs to no installed app. Only exact bundle ids, never names; read only.
final class OrphanFinderTests: XCTestCase {
    private let home = URL(filePath: "/Users/test", directoryHint: .isDirectory)

    private func find(_ fileSystem: MockFileStore, installed: Set<String>) -> [Orphan] {
        OrphanFinder(
            fileSystem: fileSystem, diskIndex: DiskIndex(fileSystem: fileSystem),
            installed: StubInstalledApps(installed), homeDirectory: home
        ).orphans()
    }

    func testFilesOfAnAppThatIsGoneAreFoundAndGroupedByBundleID() {
        let fileSystem = MockFileStore()
        fileSystem.addFile("/Users/test/Library/Caches/com.gone.Editor/c", size: 100)
        fileSystem.addFile("/Users/test/Library/Preferences/com.gone.Editor.plist", size: 5)
        fileSystem.addFile("/Users/test/Library/Saved Application State/com.gone.Editor.savedState/w", size: 7)
        fileSystem.addFile("/Users/test/Library/Containers/com.gone.Editor/Data/x", size: 50)
        addAgent("com.gone.Editor.updater", program: "/Applications/Editor.app/Contents/MacOS/updater", to: fileSystem)
        fileSystem.addFile("/Users/test/Library/Caches/com.here.App/c", size: 9)

        let orphans = find(fileSystem, installed: ["com.here.App"])

        XCTAssertEqual(orphans.map(\.bundleID), ["com.gone.Editor", "com.gone.Editor.updater"])
        let editor = orphans[0]
        XCTAssertEqual(editor.leftovers.map { PathMath.path(of: $0.path) }, [
            "/Users/test/Library/Caches/com.gone.Editor", "/Users/test/Library/Containers/com.gone.Editor",
            "/Users/test/Library/Preferences/com.gone.Editor.plist",
            "/Users/test/Library/Saved Application State/com.gone.Editor.savedState"
        ])
        XCTAssertEqual(editor.size, 162)
    }

    private func addAgent(_ label: String, program: String?, to fileSystem: MockFileStore) {
        let plist = LaunchAgentPlist(label: label, programArguments: program.map { [$0, "--run"] })
        let data = (try? PropertyListEncoder().encode(plist)) ?? Data()
        fileSystem.addFileData("/Users/test/Library/LaunchAgents/\(label).plist", data)
    }

    /// Homebrew services and other command-line tools are not apps, yet their agents are in use.
    func testAnAgentWhoseProgramExistsIsNotAnOrphan() {
        let fileSystem = MockFileStore()
        fileSystem.addFile("/opt/homebrew/opt/redis/bin/redis-server", size: 1)
        addAgent("homebrew.mxcl.redis", program: "/opt/homebrew/opt/redis/bin/redis-server", to: fileSystem)
        fileSystem.addFile("/Users/test/Library/Caches/Homebrew.mxcl.Redis/c", size: 1)
        fileSystem.addFile("/Users/test/Library/Preferences/homebrew.mxcl.redis.extra.plist", size: 1)

        XCTAssertEqual(find(fileSystem, installed: []), [], "the agent and everything under its id is in use")
    }

    func testAnAgentThatStartsNothingIsAnOrphan() {
        let fileSystem = MockFileStore()
        addAgent("homebrew.mxcl.gone", program: "/opt/homebrew/opt/gone/bin/gone", to: fileSystem)
        addAgent("com.gone.Empty", program: nil, to: fileSystem)

        XCTAssertEqual(find(fileSystem, installed: []).map(\.bundleID).sorted(), ["com.gone.Empty", "homebrew.mxcl.gone"])
    }

    func testAnAgentThatCannotBeCheckedIsNotReported() {
        let fileSystem = MockFileStore()
        addAgent("com.some.Tool", program: "tool", to: fileSystem)
        fileSystem.addFileData("/Users/test/Library/LaunchAgents/com.some.Broken.plist", Data("broken".utf8))

        XCTAssertEqual(find(fileSystem, installed: []), [])
    }

    func testPartsOfInstalledAppsAreNotOrphans() {
        let fileSystem = MockFileStore()
        fileSystem.addFile("/Users/test/Library/Containers/com.here.App.ShareExtension/x", size: 1)
        fileSystem.addFile("/Users/test/Library/Preferences/com.here.App.helper.plist", size: 1)
        fileSystem.addFile("/Users/test/Library/Caches/COM.HERE.APP/c", size: 1)
        XCTAssertEqual(find(fileSystem, installed: ["com.here.App"]), [])
    }

    func testAppleNamesAndNonBundleIDsAreNeverReported() {
        let fileSystem = MockFileStore()
        fileSystem.addFile("/Users/test/Library/Caches/com.apple.Safari/c", size: 1)
        fileSystem.addFile("/Users/test/Library/Preferences/com.apple.finder.plist", size: 1)
        fileSystem.addFile("/Users/test/Library/Caches/Homebrew/c", size: 1)
        fileSystem.addFile("/Users/test/Library/Caches/pip/c", size: 1)
        fileSystem.addFile("/Users/test/Library/Preferences/.GlobalPreferences.plist", size: 1)
        fileSystem.addFile("/Users/test/Library/Preferences/loginwindow.plist", size: 1)
        fileSystem.addFile("/Users/test/Library/Caches/example.com/c", size: 1)
        XCTAssertEqual(find(fileSystem, installed: []), [])
    }

    func testLinksAndProtectedPathsAreSkipped() {
        let fileSystem = MockFileStore()
        fileSystem.addSymbolicLink("/Users/test/Library/Preferences/com.gone.Dotfiles.plist")
        XCTAssertEqual(find(fileSystem, installed: []), [])
    }

    func testNoLibraryNoOrphans() {
        XCTAssertEqual(find(MockFileStore(), installed: []), [])
    }

    /// The name rules of `bundleID(of:suffix:)`: three or more parts, ASCII letters/digits/`-`/`_`,
    /// a letter-only first part, no `com.apple.`, and the folder's suffix.
    func testBundleIDNameEdgeCases() {
        let fileSystem = MockFileStore()
        fileSystem.addFile("/Users/test/Library/Caches/com.under_score.App/c", size: 1)
        fileSystem.addFile("/Users/test/Library/Caches/com.hy-phen.App2/c", size: 1)
        fileSystem.addFile("/Users/test/Library/Caches/com.sp ace.App/c", size: 1)
        fileSystem.addFile("/Users/test/Library/Caches/3com.gone.App/c", size: 1)
        fileSystem.addFile("/Users/test/Library/Caches/com..empty.App/c", size: 1)
        fileSystem.addFile("/Users/test/Library/Preferences/com.gone.Plain", size: 1)
        fileSystem.addFile("/Users/test/Library/Preferences/com.gone.NoSuffix", size: 1)

        let orphans = find(fileSystem, installed: [])

        XCTAssertEqual(orphans.map(\.bundleID).sorted(),
                       ["com.hy-phen.App2", "com.under_score.App"], "only well-formed bundle ids are orphans")
    }
}
