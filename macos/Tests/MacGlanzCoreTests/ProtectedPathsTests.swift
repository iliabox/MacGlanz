// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import XCTest

/// REQ-SAF-02: system locations are read-only.
final class ProtectedPathsTests: XCTestCase {
    private let home = URL(filePath: "/Users/test", directoryHint: .isDirectory)

    private func isProtected(_ path: String) -> Bool {
        ProtectedPaths.isProtected(URL(filePath: path), homeDirectory: home)
    }

    func testSystemPrefixesAndEverythingBelowThemAreProtected() {
        for path in ["/System", "/System/Library/Kernels/kernel", "/usr/bin/true", "/bin/ls", "/sbin/mount",
                     "/private/etc/hosts", "/Library/Apple/System", "/dev/null"] {
            XCTAssertTrue(isProtected(path), path)
        }
    }

    func testEtcAliasAndCaseVariantsAreProtected() {
        XCTAssertTrue(isProtected("/etc/hosts"))
        XCTAssertTrue(isProtected("/SYSTEM/Library"))
        XCTAssertTrue(isProtected("/usr/../usr/lib"))
    }

    func testPrefixMatchingIsPerComponent() {
        XCTAssertFalse(isProtected("/usrdata/file"))
        XCTAssertFalse(isProtected("/Systemic/file"))
    }

    func testTopLevelAndHomeFoldersAreProtectedOnlyAsAWhole() {
        for path in ["/", "/Applications", "/Library", "/Users", "/Users/test", "/Users/test/Library", "/Users/test/Documents"] {
            XCTAssertTrue(isProtected(path), path)
        }
        XCTAssertFalse(isProtected("/Library/Caches/com.example.app"))
        XCTAssertFalse(isProtected("/Users/test/Library/Caches/com.example.app/blob"))
        XCTAssertFalse(isProtected("/Users/test/Documents/old.zip"))
    }

    func testFoldersProtectedOnlyAsAWholeCanStillBeLookedInto() {
        let canEnter = { (path: String) in ProtectedPaths.canEnter(URL(filePath: path), homeDirectory: self.home) }
        for path in ["/Users/test", "/Users/test/Documents", "/Applications", "/Library/Caches"] {
            XCTAssertTrue(canEnter(path), path)
        }
        for path in ["/System", "/usr/lib", "/private/etc", "/etc", "/Library/Apple/System"] {
            XCTAssertFalse(canEnter(path), path)
        }
    }

    /// Personal data in ~/Library is read-only as a whole subtree.
    func testPersonalDataInLibraryIsProtectedWithEverythingBelow() {
        for path in [
            "/Users/test/Library/Keychains", "/Users/test/Library/Keychains/login.keychain-db",
            "/Users/test/Library/Mobile Documents/com~apple~CloudDocs/Report.pages",
            "/Users/test/Library/Mail/V10/MailData", "/Users/test/Library/Messages/chat.db",
            "/Users/test/Library/Containers/com.apple.Safari", "/Users/test/Library/Containers/com.apple.mail/Data/x",
            "/Users/test/Library/Containers/COM.APPLE.Notes/Data", "/Users/test/library/keychains/x",
            "/Users/test/Library/Group Containers/group.com.apple.notes/NoteStore.sqlite",
            "/Users/test/Library/Group Containers/243LU875E5.groups.com.apple.podcasts",
            "/Users/test/Library/Calendars/x.calendar", "/Users/test/Library/Application Support/AddressBook/Sources",
            "/Users/test/.ssh", "/Users/test/.ssh/id_ed25519", "/Users/test/.gnupg/private-keys-v1.d"
        ] {
            XCTAssertTrue(isProtected(path), path)
        }
        for path in [
            "/Users/test/Library/Containers/com.example.app/Data/Library/Caches/x",
            "/Users/test/Library/Containers/com.applesauce.app", "/Users/test/Library/Mailboxes-old",
            "/Users/test/Library/Group Containers/group.com.example.app", "/Users/test/.ssh-old",
            "/Users/test/Library/Caches/com.apple.Safari/Cache.db"
        ] {
            XCTAssertFalse(isProtected(path), path)
        }
    }

    /// One app's folder may go; the folder with every app's data never.
    func testSharedLibraryFoldersAreProtectedOnlyAsAWhole() {
        for folder in ["Application Support", "Caches", "Containers", "Group Containers", "Preferences",
                       "Saved Application State", "LaunchAgents", "Logs", "Developer"] {
            let path = "/Users/test/Library/" + folder
            let url = URL(filePath: path)
            XCTAssertTrue(isProtected(path), path)
            XCTAssertFalse(isProtected(path + "/com.example.app"), path)
            XCTAssertTrue(ProtectedPaths.canEnter(url, homeDirectory: home), path)
            XCTAssertTrue(ProtectedPaths.canBeRuleRoot(url, homeDirectory: home), path)
        }
        XCTAssertFalse(ProtectedPaths.canBeRuleRoot(URL(filePath: "/Users/test/.ssh"), homeDirectory: home))
    }

    func testScannersDoNotLookIntoPersonalDataInLibrary() {
        let canEnter = { (path: String) in ProtectedPaths.canEnter(URL(filePath: path), homeDirectory: self.home) }
        XCTAssertFalse(canEnter("/Users/test/Library/Keychains"))
        XCTAssertFalse(canEnter("/Users/test/Library/Containers/com.apple.Safari/Data"))
        XCTAssertTrue(canEnter("/Users/test/Library/Containers"))
        XCTAssertTrue(canEnter("/Users/test/Library/Containers/com.example.app"))
    }

    /// SPEC-021: tmp areas under /private may be rule roots; other protected-as-a-whole folders may not.
    func testCanBeRuleRoot() {
        let canBeRoot = { (path: String) in ProtectedPaths.canBeRuleRoot(URL(filePath: path), homeDirectory: self.home) }
        XCTAssertTrue(canBeRoot("/private/tmp"))
        XCTAssertTrue(canBeRoot("/tmp")) // alias of /private/tmp
        XCTAssertTrue(canBeRoot("/private/var/tmp"))
        XCTAssertTrue(canBeRoot("/private/var/folders"))
        XCTAssertFalse(canBeRoot("/System"))
        XCTAssertFalse(canBeRoot("/System/Library/Caches"))
        XCTAssertFalse(canBeRoot("/Applications"))
        XCTAssertFalse(canBeRoot("/private"))
        XCTAssertTrue(canBeRoot("/private/var"))
        XCTAssertFalse(canBeRoot("/Users/test"))
        XCTAssertFalse(canBeRoot("/Users/test/Documents"))
    }

    /// SPEC-022 REQ-SEC-10: a folder that holds a protected subtree is protected as a whole.
    func testAncestorOfProtectedTreeIsProtected() {
        let home = URL(filePath: "/Users/test", directoryHint: .isDirectory)

        XCTAssertTrue(ProtectedPaths.isProtected(URL(filePath: "/Users/test/Library/Application Support"), homeDirectory: home))
        XCTAssertTrue(ProtectedPaths.isProtected(URL(filePath: "/Users"), homeDirectory: home))
        XCTAssertTrue(ProtectedPaths.isProtected(URL(filePath: "/Users/test/Library/Containers"), homeDirectory: home))
        XCTAssertTrue(ProtectedPaths.isProtected(URL(filePath: "/Users/test/Library/Group Containers"), homeDirectory: home))
        XCTAssertFalse(
            ProtectedPaths.isProtected(URL(filePath: "/Users/test/Library/Application Support/SomeApp"), homeDirectory: home),
            "one app's own folder may still go"
        )
    }

    /// Every app keeps its web data in these, so only an app's own item inside may ever go.
    func testTheWebDataFoldersAreProtectedAsAWholeAndMayStillRootARule() {
        let home = URL(filePath: "/Users/test", directoryHint: .isDirectory)
        for folder in ["HTTPStorages", "WebKit"] {
            let whole = home.appending(path: "Library/\(folder)", directoryHint: .isDirectory)
            XCTAssertTrue(ProtectedPaths.isProtected(whole, homeDirectory: home), folder)
            XCTAssertFalse(ProtectedPaths.isProtected(whole.appending(component: "com.example.App"), homeDirectory: home), folder)
            XCTAssertTrue(ProtectedPaths.canBeRuleRoot(whole, homeDirectory: home), folder)
            XCTAssertTrue(ProtectedPaths.canEnter(whole, homeDirectory: home), folder)
        }
    }

    private static let magicPrefixes = ["/.nofollow", "/.NoFollow", "/.resolve/1", "/.resolve/4", "/.resolve/1/.nofollow"]

    func testProtectedPlacesStayProtectedUnderTheMagicPrefixes() {
        for prefix in Self.magicPrefixes {
            for path in [
                "/System/Library", "/etc/hosts", "/Users", "/Users/test/Documents", "/Users/test/Library/Keychains/login.keychain-db",
                "/Users/test/Library/Mail/V10", "/Users/test/.ssh/id_ed25519", "/Users/test/Library/Containers/com.apple.mail/Data"
            ] {
                XCTAssertTrue(isProtected(prefix + path), prefix + path)
            }
            let keychains = URL(filePath: prefix + "/Users/test/Library/Keychains")
            XCTAssertFalse(ProtectedPaths.canEnter(keychains, homeDirectory: home), prefix)
            let documents = URL(filePath: prefix + "/Users/test/Documents")
            XCTAssertFalse(ProtectedPaths.canBeRuleRoot(documents, homeDirectory: home), prefix)
            XCTAssertFalse(isProtected(prefix + "/Users/test/Library/Caches/com.example.app"), prefix)
        }
    }

    /// The real disk: resolving a link leaves the prefix on the answer.
    func testALinkBehindAMagicPrefixIsFollowedToAProtectedPlace() throws {
        let base = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        let keys = base.appending(path: ".ssh", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: keys, withIntermediateDirectories: true)
        try Data("key".utf8).write(to: keys.appending(path: "id"))
        defer { try? FileManager.default.removeItem(at: base) }
        let link = base.appending(path: "link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: keys)

        for prefix in ["/.nofollow", "/.resolve/1"] {
            for path in [keys.appending(path: "id"), link.appending(path: "id")] {
                let spelled = URL(filePath: prefix + path.path(percentEncoded: false))
                XCTAssertTrue(ProtectedPaths.isProtected(spelled, homeDirectory: base), spelled.path())
            }
        }
    }
}
