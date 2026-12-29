// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import MacGlanzScan
import TestingUtilities
import XCTest

/// What a folder the person chose may hold.
extension SimilarPhotoFinderTests {
    func testTheTrashOfADriveIsNotSearched() async {
        let store = MockFileStore()
        let paths = ["/Volumes/Card/a.jpg", "/Volumes/Card/.Trashes/501/b.jpg"]
        for path in paths { store.addFile(path, size: 1000) }
        let pixels = FakePixels(Dictionary(uniqueKeysWithValues: paths.map { ($0, scene()) }))

        let result = await finder(store, pixels).find(roots: [URL(filePath: "/Volumes/Card")], minSize: 0)

        XCTAssertEqual(pixels.readPaths, [paths[0]])
        XCTAssertEqual(result.groups, [])
    }

    func testAFolderInsideAPhotoLibraryIsNotSearched() async {
        let store = MockFileStore()
        let inside = "/Users/test/Pictures/Photos Library.photoslibrary/originals"
        store.addFile(inside + "/a.jpg", size: 1000)
        store.addFile(inside + "/b.jpg", size: 1000)
        let pixels = FakePixels([inside + "/a.jpg": scene(), inside + "/b.jpg": scene()])

        let result = await finder(store, pixels).find(roots: [URL(filePath: inside)], minSize: 0)

        XCTAssertEqual(pixels.readPaths, [])
        XCTAssertEqual(result.groups, [])
    }
}

/// SPEC-017 REQ-PHO-08: which chosen folders are searched, and why one is not.
extension SimilarPhotoFinderTests {
    func testSaysWhetherAChosenFolderWouldBeSearched() {
        let store = MockFileStore()
        for folder in ["Card", "Card/Skipped", "Card/.Trashes", "Old.photoslibrary"] {
            store.addFile("/Volumes/\(folder)/a.jpg", size: 1000)
        }
        let finder = SimilarPhotoFinder(
            fileSystem: store, pixels: FakePixels([:]), flags: FakeFlags(),
            ignore: IgnoreList(paths: [URL(filePath: "/Volumes/Card/Skipped")]), homeDirectory: home
        )
        let status = { (path: String) in finder.status(ofRoot: URL(filePath: path, directoryHint: .isDirectory)) }

        XCTAssertEqual(status("/Volumes/Card"), .searched)
        XCTAssertEqual(status("/Volumes/Unplugged"), .missing)
        XCTAssertEqual(status("/Volumes/Card/a.jpg"), .missing, "a file is not a folder")
        XCTAssertEqual(status("/Volumes/Card/Skipped"), .ignored)
        XCTAssertEqual(status("/Volumes/Card/.Trashes"), .offLimits)
        XCTAssertEqual(status("/Volumes/Old.photoslibrary"), .offLimits)
        XCTAssertEqual(status("/Users/test/Library/Mail"), .offLimits)
    }

    func testAFolderThatCannotBeListedIsReported() async {
        let store = MockFileStore()
        store.addUnreadableDirectory("/Volumes/Card")

        let result = await finder(store, FakePixels([:])).find(roots: [URL(filePath: "/Volumes/Card")], minSize: 0)

        XCTAssertEqual(result.warnings, ["Skipped /Volumes/Card: the folder could not be read"])
    }
}
