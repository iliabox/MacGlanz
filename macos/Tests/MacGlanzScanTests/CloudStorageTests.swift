// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import MacGlanzScan
import MacGlanzSystem
import TestingUtilities
import XCTest

/// SPEC-018: read-only cloud-storage analysis on a fake tree — local vs online-only sizes,
/// per-subfolder breakdown, provider detection, unreadable folders, symlink safety.
final class CloudStorageTests: XCTestCase {
    private let home = URL(filePath: "/Users/test", directoryHint: .isDirectory)

    /// Online-only flags from a set of paths; fresh instance per test.
    private final class FakeFlags: CloudFileFlagReading {
        let onlineOnly: Set<String>
        init(_ onlineOnly: Set<String> = []) { self.onlineOnly = onlineOnly }
        func isOnlineOnly(_ url: URL) -> Bool { onlineOnly.contains(PathMath.path(of: url)) }
    }

    private func iCloudFolder(_ store: MockFileStore) -> URL {
        URL(filePath: "/Users/test/Library/Mobile Documents/com~apple~CloudDocs", directoryHint: .isDirectory)
    }

    private func analyze(_ store: MockFileStore, flags: FakeFlags, providers: [CloudProvider] = CloudProviders.known)
        async -> CloudStorageReport {
        await CloudStorageAnalyzer(fileSystem: store, flags: flags, providers: providers).analyze(home: home)
    }

    func testReportsLocalAndOnlineOnlySizesAndCounts() async throws {
        let store = MockFileStore()
        let icloud = "/Users/test/Library/Mobile Documents/com~apple~CloudDocs"
        store.addFile("\(icloud)/doc.pdf", size: 1_000)
        store.addFile("\(icloud)/photo.heic", size: 2_000)
        store.addFile("\(icloud)/big.mov", size: 5_000)
        let flags = FakeFlags(["\(icloud)/big.mov"])
        let report = await analyze(store, flags: flags)
        let folder = try XCTUnwrap(report.folders.first)
        XCTAssertEqual(folder.provider, "iCloud Drive")
        XCTAssertEqual(folder.localBytes, 3_000)
        XCTAssertEqual(folder.onlineOnlyBytes, 5_000)
        XCTAssertEqual(folder.fileCount, 3)
        XCTAssertEqual(folder.reclaimableBytes, 3_000) // estimate: the local bytes
        XCTAssertEqual(folder.evictableItems.map(\.path).sorted(), ["\(icloud)/doc.pdf", "\(icloud)/photo.heic"])
        XCTAssertTrue(report.unreadable.isEmpty)
    }

    func testEvictionPromisesOnlyWhatIsNotShared() async throws {
        let store = MockFileStore()
        let icloud = "/Users/test/Library/Mobile Documents/com~apple~CloudDocs"
        store.addFile("\(icloud)/doc.pdf", size: 1_000)
        store.addFile("\(icloud)/clone.pdf", size: 2_000)
        store.setFreeableLimit("\(icloud)/clone.pdf", 100)

        let report = await analyze(store, flags: FakeFlags())
        let folder = try XCTUnwrap(report.folders.first)

        XCTAssertEqual(folder.localBytes, 3_000)
        XCTAssertEqual(folder.reclaimableBytes, 1_100)
        XCTAssertEqual(folder.evictableItems.map(\.freeableSize), [100, 1_000])
    }

    func testOnlineOnlyFilesCountTheirContentNotTheEmptyPlaceOnDisk() async throws {
        let store = MockFileStore()
        let icloud = "/Users/test/Library/Mobile Documents/com~apple~CloudDocs"
        store.addDatalessFile("\(icloud)/Work/big.mov", logicalSize: 5_000)
        let report = await analyze(store, flags: FakeFlags(["\(icloud)/Work/big.mov"]))
        let folder = try XCTUnwrap(report.folders.first)
        XCTAssertEqual(folder.onlineOnlyBytes, 5_000)
        XCTAssertEqual(folder.subfolders.first?.onlineOnlyBytes, 5_000)
        XCTAssertEqual(folder.localBytes, 0)
    }

    func testBreaksDownByTopLevelSubfolder() async throws {
        let store = MockFileStore()
        let icloud = "/Users/test/Library/Mobile Documents/com~apple~CloudDocs"
        store.addFile("\(icloud)/Work/a.pdf", size: 100)
        store.addFile("\(icloud)/Work/b.pdf", size: 200)
        store.addFile("\(icloud)/Personal/c.pdf", size: 400)
        store.addFile("\(icloud)/root.pdf", size: 50)
        let report = await analyze(store, flags: FakeFlags())
        let folder = try XCTUnwrap(report.folders.first)
        XCTAssertEqual(folder.subfolders.count, 3)
        let work = try XCTUnwrap(folder.subfolders.first { $0.name == "Work" })
        XCTAssertEqual(work.localBytes, 300)
        XCTAssertEqual(work.fileCount, 2)
        let personal = try XCTUnwrap(folder.subfolders.first { $0.name == "Personal" })
        XCTAssertEqual(personal.localBytes, 400)
        // A file directly in the provider root counts under its own name.
        let root = try XCTUnwrap(folder.subfolders.first { $0.name == "root.pdf" })
        XCTAssertEqual(root.localBytes, 50)
    }

    func testDetectsProvidersByFolderAndMarkerAndEmptyState() async throws {
        let store = MockFileStore()
        // Dropbox folder exists but the marker is missing: not listed (§6).
        store.addDirectory("/Users/test/Dropbox")
        store.addFile("/Users/test/Dropbox/x.txt", size: 10)
        var report = await analyze(store, flags: FakeFlags())
        XCTAssertTrue(report.folders.isEmpty)
        XCTAssertTrue(report.unreadable.isEmpty)

        // With the marker, Dropbox is listed.
        store.addFile("/Users/test/.dropbox/instance.db", size: 1)
        report = await analyze(store, flags: FakeFlags())
        XCTAssertEqual(report.folders.map(\.provider), ["Dropbox"])
        XCTAssertEqual(report.folders.first?.localBytes, 10)
    }

    func testUnreadableFolderIsReportedNotFatal() async throws {
        let store = MockFileStore()
        store.addUnreadableDirectory("/Users/test/Library/Mobile Documents/com~apple~CloudDocs")
        store.addDirectory("/Users/test/Dropbox")
        store.addFile("/Users/test/Dropbox/x.txt", size: 10)
        store.addFile("/Users/test/.dropbox/instance.db", size: 1)
        let report = await analyze(store, flags: FakeFlags())
        XCTAssertEqual(report.folders.map(\.provider), ["Dropbox"])
        XCTAssertEqual(report.unreadable, ["/Users/test/Library/Mobile Documents/com~apple~CloudDocs"])
    }

    func testSymlinksAreNeverFollowed() async throws {
        let store = MockFileStore()
        let icloud = "/Users/test/Library/Mobile Documents/com~apple~CloudDocs"
        store.addSymbolicLink("\(icloud)/loop")
        store.addFile("\(icloud)/real.pdf", size: 100)
        let report = await analyze(store, flags: FakeFlags())
        let folder = try XCTUnwrap(report.folders.first)
        XCTAssertEqual(folder.fileCount, 1)
        XCTAssertEqual(folder.localBytes, 100)
    }

    func testAllKnownProvidersAreDetectedByFolderAndMarker() async throws {
        let store = MockFileStore()
        store.addDirectory("/Users/test/OneDrive")
        store.addFile("/Users/test/Library/Application Support/OneDrive/settings.dat", size: 1)
        store.addFile("/Users/test/OneDrive/a.txt", size: 100)
        store.addDirectory("/Users/test/Google Drive") // no marker → not listed
        store.addFile("/Users/test/Google Drive/b.txt", size: 200)
        let report = await analyze(store, flags: FakeFlags())
        XCTAssertEqual(report.folders.map(\.provider), ["OneDrive"])
        XCTAssertEqual(report.folders.first?.localBytes, 100)
    }

    func testFindsProvidersUnderLibraryCloudStorageOnDisk() async throws {
        let home = URL.temporaryDirectory.resolvingSymlinksInPath()
            .appending(path: UUID().uuidString, directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: home) }
        let cloud = home.appending(path: "Library/CloudStorage", directoryHint: .isDirectory)
        // Other providers and look-alike names are not listed.
        let names = [
            "Dropbox", "GoogleDrive-me@example.com", "OneDrive-Contoso", "OneDrive-Personal",
            "Box-Box", "DropboxOther"
        ]
        for name in names {
            let folder = cloud.appending(path: name, directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data("x".utf8).write(to: folder.appending(path: "a.txt"))
        }
        // What macOS leaves at the old place after the move: a link, not a second folder.
        try FileManager.default.createSymbolicLink(
            at: home.appending(path: "Dropbox"), withDestinationURL: cloud.appending(path: "Dropbox")
        )
        try FileManager.default.createDirectory(
            at: home.appending(path: ".dropbox"), withIntermediateDirectories: true
        )
        try Data().write(to: home.appending(path: ".dropbox/instance.db"))

        let analyzer = CloudStorageAnalyzer(fileSystem: FileManagerFileSystem(), flags: FakeFlags())
        let report = await analyzer.analyze(home: home)
        XCTAssertEqual(report.folders.map(\.provider), ["Dropbox", "Google Drive", "OneDrive", "OneDrive"])
        XCTAssertEqual(report.folders.map { URL(filePath: $0.path).lastPathComponent }, Array(names.prefix(4)))
        XCTAssertEqual(report.folders.map(\.fileCount), [1, 1, 1, 1])
        XCTAssertTrue(report.unreadable.isEmpty)
    }

    /// The App Store edition: `Library/CloudStorage` cannot be listed, a folder chosen in it can.
    func testChosenProviderFolderIsFoundWhenCloudStorageCannotBeListed() async throws {
        let store = MockFileStore()
        let cloud = "/Users/test/Library/CloudStorage"
        store.addUnreadableDirectory(cloud)
        store.addFile("\(cloud)/OneDrive-Personal/a.txt", size: 100)
        store.addFile("\(cloud)/Dropbox/b.txt", size: 200)
        func analyze(chosen: [String]) async -> CloudStorageReport {
            let roots = chosen.map { URL(filePath: $0, directoryHint: .isDirectory) }
            return await CloudStorageAnalyzer(fileSystem: store, flags: FakeFlags(), chosenRoots: { roots })
                .analyze(home: home)
        }

        let chosen = await analyze(chosen: ["\(cloud)/OneDrive-Personal", "/Users/test/Pictures"])
        XCTAssertEqual(chosen.folders.map(\.path), ["\(cloud)/OneDrive-Personal"])
        XCTAssertTrue(chosen.unreadable.isEmpty)

        // Nothing chosen there: the report says what it could not look into.
        let nothing = await analyze(chosen: [])
        XCTAssertTrue(nothing.folders.isEmpty)
        XCTAssertEqual(nothing.unreadable, [cloud])
    }

    func testChosenFolderIsNotListedTwice() async throws {
        let store = MockFileStore()
        let dropbox = "/Users/test/Library/CloudStorage/Dropbox"
        store.addFile("\(dropbox)/a.txt", size: 100)
        let analyzer = CloudStorageAnalyzer(
            fileSystem: store, flags: FakeFlags(),
            chosenRoots: { [URL(filePath: dropbox, directoryHint: .isDirectory)] }
        )
        let report = await analyzer.analyze(home: home)
        XCTAssertEqual(report.folders.map(\.path), [dropbox])
    }

    func testOnlineOnlyBytesAreCountedPerSubfolder() async throws {
        let store = MockFileStore()
        let icloud = "/Users/test/Library/Mobile Documents/com~apple~CloudDocs"
        store.addFile("\(icloud)/Docs/local.pdf", size: 300)
        store.addFile("\(icloud)/Docs/cloud.pdf", size: 700)
        let flags = FakeFlags(["\(icloud)/Docs/cloud.pdf"])
        let report = await analyze(store, flags: flags)
        let folder = try XCTUnwrap(report.folders.first)
        XCTAssertEqual(folder.localBytes, 300)
        XCTAssertEqual(folder.onlineOnlyBytes, 700)
        let docs = try XCTUnwrap(folder.subfolders.first { $0.name == "Docs" })
        XCTAssertEqual(docs.localBytes, 300)
        XCTAssertEqual(docs.onlineOnlyBytes, 700)
        XCTAssertEqual(docs.fileCount, 2)
    }

    func testDepthBeyondTheCapIsNotWalked() async throws {
        let store = MockFileStore()
        let icloud = "/Users/test/Library/Mobile Documents/com~apple~CloudDocs"
        var deep = icloud
        for level in 0..<(CloudStorageAnalyzer.maxDepth + 2) {
            deep += "/d\(level)"
            store.addDirectory(deep)
        }
        store.addFile("\(deep)/deep.txt", size: 999)
        let report = await analyze(store, flags: FakeFlags())
        XCTAssertEqual(report.folders.first?.fileCount, 0)
        XCTAssertEqual(report.folders.first?.localBytes, 0)
    }

    func testEvictableItemsAreLargestFirstAndCapped() async throws {
        let store = MockFileStore()
        let icloud = "/Users/test/Library/Mobile Documents/com~apple~CloudDocs"
        for index in 0..<CloudStorageAnalyzer.maxEvictableItems + 10 {
            store.addFile("\(icloud)/f\(index).bin", size: Int64(index + 1))
        }
        let report = await analyze(store, flags: FakeFlags())
        let items = try XCTUnwrap(report.folders.first).evictableItems
        XCTAssertEqual(items.count, CloudStorageAnalyzer.maxEvictableItems)
        XCTAssertEqual(items.first?.size, Int64(CloudStorageAnalyzer.maxEvictableItems + 10))
        XCTAssertTrue(items.map(\.size) == items.map(\.size).sorted(by: >))
    }
}
