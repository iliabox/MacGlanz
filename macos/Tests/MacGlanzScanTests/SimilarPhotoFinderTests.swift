// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import MacGlanzScan
import Synchronization
import TestingUtilities
import XCTest

/// SPEC-017: the similar-photos finder on a fake file tree and a fake pixel reader — grouping,
/// placeholders never downloaded, corrupt files skipped, Live Photo companions reported.
final class SimilarPhotoFinderTests: XCTestCase {
    private let home = URL(filePath: "/Users/test", directoryHint: .isDirectory)

    /// Programmed pixel buffers by path; paths not in the map read as nil (corrupt/unsupported).
    private final class FakePixels: ImagePixelReading, @unchecked Sendable {
        private let state = Mutex<(buffers: [String: PixelBuffer], readPaths: [String])>(([:], []))
        /// Runs on every decode, on the searching task.
        let onRead: @Sendable () -> Void
        init(_ buffers: [String: PixelBuffer], onRead: @escaping @Sendable () -> Void = {}) {
            self.onRead = onRead
            state.withLock { $0.buffers = buffers }
        }
        func pixels(of url: URL) -> PixelBuffer? {
            let path = PathMath.path(of: url)
            onRead()
            return state.withLock { state in
                state.readPaths.append(path)
                return state.buffers[path]
            }
        }
        var readPaths: [String] { state.withLock { $0.readPaths } }
    }

    private final class FakeFlags: CloudFileFlagReading {
        let onlineOnly: Set<String>
        init(_ onlineOnly: Set<String> = []) { self.onlineOnly = onlineOnly }
        func isOnlineOnly(_ url: URL) -> Bool { onlineOnly.contains(PathMath.path(of: url)) }
    }

    /// A simple synthetic scene buffer (bright square on dark background).
    private func scene(_ seed: UInt8 = 240) -> PixelBuffer {
        let width = 64
        let height = 64
        var pixels = [UInt8](repeating: 20, count: width * height * 4)
        for rowPix in 16..<48 {
            for colPix in 16..<48 {
                let offset = (rowPix * width + colPix) * 4
                pixels[offset] = seed
                pixels[offset + 1] = seed
                pixels[offset + 2] = seed
            }
        }
        for index in stride(from: 3, to: pixels.count, by: 4) { pixels[index] = 255 }
        return PixelBuffer(pixels: pixels, width: width, height: height)
    }

    func testAClonedPhotoSaysWhatRemovalFrees() async {
        let store = MockFileStore()
        store.addFile("/Users/test/Pictures/a.jpg", size: 1000)
        store.addFile("/Users/test/Pictures/b.jpg", size: 1000)
        store.setFreeableLimit("/Users/test/Pictures/b.jpg", 0)
        let pixels = FakePixels(["/Users/test/Pictures/a.jpg": scene(), "/Users/test/Pictures/b.jpg": scene()])

        let result = await finder(store, pixels).find(roots: [URL(filePath: "/Users/test/Pictures")], minSize: 0)

        XCTAssertEqual(result.groups.first?.photos.map(\.size), [1000, 1000])
        XCTAssertEqual(result.groups.first?.photos.map(\.freeableSize), [1000, 0])
    }

    private func finder(_ store: MockFileStore, _ pixels: FakePixels, flags: FakeFlags = FakeFlags()) -> SimilarPhotoFinder {
        SimilarPhotoFinder(
            fileSystem: store, pixels: pixels, flags: flags, ignore: IgnoreList(), homeDirectory: home
        )
    }

    func testGroupsNearIdenticalPhotos() async throws {
        let store = MockFileStore()
        store.addFile("/Users/test/Pictures/a.jpg", size: 2_000_000)
        store.addFile("/Users/test/Pictures/b.jpg", size: 5_000_000)
        store.addFile("/Users/test/Pictures/c.jpg", size: 3_000_000)
        let pixels = FakePixels([
            "/Users/test/Pictures/a.jpg": scene(),
            "/Users/test/Pictures/b.jpg": scene(), // same scene, different file size
            "/Users/test/Pictures/c.jpg": PixelBuffer(pixels: [UInt8](repeating: 200, count: 64 * 64 * 4), width: 64, height: 64)
        ])
        let result = await finder(store, pixels).find(roots: [home.appending(path: "Pictures")], minSize: 1)
        XCTAssertEqual(result.groups.count, 1)
        XCTAssertEqual(result.groups.first?.photos.map(\.path).sorted(), [
            "/Users/test/Pictures/a.jpg", "/Users/test/Pictures/b.jpg"
        ])
        XCTAssertTrue(result.placeholders.isEmpty)
    }

    func testPlaceholdersAreListedAndNeverSentToTheDecoder() async throws {
        let store = MockFileStore()
        let placeholder = "/Users/test/Pictures/IMG_0001.heic"
        store.addFile(placeholder, size: 4096)
        store.addFile("/Users/test/Pictures/IMG_0002.heic", size: 2_000_000)
        let pixels = FakePixels(["/Users/test/Pictures/IMG_0002.heic": scene()])
        let flags = FakeFlags([placeholder])
        let result = await finder(store, pixels, flags: flags).find(roots: [home.appending(path: "Pictures")], minSize: 1)
        XCTAssertEqual(result.placeholders.map(\.path), [placeholder])
        XCTAssertTrue(result.placeholders.first?.iCloudPlaceholder == true)
        XCTAssertFalse(pixels.readPaths.contains(placeholder), "a placeholder is never downloaded/decoded")
        XCTAssertEqual(result.groups, [])
    }

    func testCorruptAndUnsupportedFilesAreSkippedWithWarning() async throws {
        let store = MockFileStore()
        store.addFile("/Users/test/Pictures/corrupt.jpg", size: 1_000_000) // not in the pixel map → nil
        store.addFile("/Users/test/Pictures/notes.txt", size: 1_000_000) // not an image extension
        store.addFile("/Users/test/Pictures/real.jpg", size: 1_000_000)
        let pixels = FakePixels(["/Users/test/Pictures/real.jpg": scene()])
        let result = await finder(store, pixels).find(roots: [home.appending(path: "Pictures")], minSize: 1)
        XCTAssertEqual(result.groups, [])
        XCTAssertEqual(result.warnings, ["Skipped /Users/test/Pictures/corrupt.jpg: unsupported or corrupt image"])
        XCTAssertFalse(pixels.readPaths.contains("/Users/test/Pictures/notes.txt"))
    }

    func testMinSizeProtectedAndSymlinksAreRespected() async throws {
        let store = MockFileStore()
        store.addFile("/Users/test/Pictures/tiny.jpg", size: 10) // below minSize
        store.addSymbolicLink("/Users/test/Pictures/link.jpg")
        store.addFile("/System/Library/protected.jpg", size: 5_000_000) // protected path
        let pixels = FakePixels([:])
        let result = await finder(store, pixels).find(roots: [home, URL(filePath: "/System/Library")], minSize: 1000)
        XCTAssertTrue(result.groups.isEmpty)
        XCTAssertTrue(pixels.readPaths.isEmpty, "nothing may be decoded: \(pixels.readPaths)")
    }

    func testLivePhotoCompanionsAreReported() async throws {
        let store = MockFileStore()
        store.addFile("/Users/test/Pictures/IMG_1.heic", size: 2_000_000)
        store.addFile("/Users/test/Pictures/IMG_1.mov", size: 3_000_000)
        // A single photo is not a group; the companion is still attached to the photo record.
        // (Find it through a second, similar photo to form a group.)
        store.addFile("/Users/test/Pictures/IMG_2.heic", size: 2_100_000)
        let pixels2 = FakePixels([
            "/Users/test/Pictures/IMG_1.heic": scene(),
            "/Users/test/Pictures/IMG_2.heic": scene()
        ])
        let result2 = await finder(store, pixels2).find(roots: [home.appending(path: "Pictures")], minSize: 1)
        let group = try XCTUnwrap(result2.groups.first)
        let img1 = try XCTUnwrap(group.photos.first { $0.path == "/Users/test/Pictures/IMG_1.heic" })
        XCTAssertEqual(img1.livePhotoCompanion, "/Users/test/Pictures/IMG_1.mov")
        XCTAssertFalse(pixels2.readPaths.contains("/Users/test/Pictures/IMG_1.mov"), "the .mov companion is never decoded")
    }

    func testOnlyACompanionThatIsListedIsAskedFor() async {
        let store = MockFileStore()
        for name in ["a.heic", "A.MOV", "b.heic"] { store.addFile("/Users/test/Pictures/\(name)", size: 1_000_000) }
        let fileSystem = CancellingFileSystem(base: store, onList: {})
        let finder = SimilarPhotoFinder(
            fileSystem: fileSystem,
            pixels: FakePixels(["/Users/test/Pictures/a.heic": scene(), "/Users/test/Pictures/b.heic": scene()]),
            flags: FakeFlags(), ignore: IgnoreList(), homeDirectory: home
        )

        _ = await finder.find(roots: [], minSize: 1)

        XCTAssertFalse(fileSystem.asked.contains("/Users/test/Pictures/b.mov"), "no disk question for a file not there")
        XCTAssertTrue(fileSystem.asked.contains("/Users/test/Pictures/a.mov"))
    }

    func testPHashAlgorithmGroupsTheSameSceneWhenOptedIn() async throws {
        let store = MockFileStore()
        store.addFile("/Users/test/Pictures/a.heic", size: 2_000_000)
        store.addFile("/Users/test/Pictures/b.heic", size: 2_100_000)
        let pixels = FakePixels([
            "/Users/test/Pictures/a.heic": scene(),
            "/Users/test/Pictures/b.heic": scene()
        ])
        let finder = SimilarPhotoFinder(
            fileSystem: store, pixels: pixels, flags: FakeFlags(), ignore: IgnoreList(), homeDirectory: home,
            algorithm: .phash
        )
        let result = await finder.find(roots: [home.appending(path: "Pictures")], minSize: 1)
        XCTAssertEqual(result.groups.count, 1)
        XCTAssertEqual(result.groups.first?.photos.count, 2)
    }

    func testEmptyRootsFallBackToTheDefaultRoots() async throws {
        let store = MockFileStore()
        store.addFile("/Users/test/Pictures/solo.jpg", size: 1_000_000)
        store.addFile("/Users/test/Pictures/other.jpg", size: 1_000_000)
        let pixels = FakePixels([
            "/Users/test/Pictures/solo.jpg": scene(),
            "/Users/test/Pictures/other.jpg": scene()
        ])
        // roots: [] → defaultRoots(home) = ~/Pictures.
        let result = await finder(store, pixels).find(roots: [], minSize: 1)
        XCTAssertEqual(result.groups.count, 1)
    }

    func testIgnoredPathsAreNotRead() async throws {
        let store = MockFileStore()
        store.addFile("/Users/test/Pictures/ignored/a.jpg", size: 1_000_000)
        store.addFile("/Users/test/Pictures/kept/b.jpg", size: 1_000_000)
        store.addFile("/Users/test/Pictures/kept/c.jpg", size: 1_000_000)
        let pixels = FakePixels([
            "/Users/test/Pictures/kept/b.jpg": scene(),
            "/Users/test/Pictures/kept/c.jpg": scene()
        ])
        let ignore = IgnoreList(paths: [URL(filePath: "/Users/test/Pictures/ignored")])
        let finder = SimilarPhotoFinder(
            fileSystem: store, pixels: pixels, flags: FakeFlags(), ignore: ignore, homeDirectory: home
        )
        let result = await finder.find(roots: [home.appending(path: "Pictures")], minSize: 1)
        XCTAssertFalse(pixels.readPaths.contains("/Users/test/Pictures/ignored/a.jpg"))
        XCTAssertEqual(result.groups.count, 1)
        XCTAssertEqual(result.groups.first?.photos.count, 2)
    }

    func testDepthBeyondTheCapIsNotWalked() async throws {
        let store = MockFileStore()
        var deep = "/Users/test/Pictures"
        for level in 0..<(SimilarPhotoFinder.maxDepth + 2) {
            deep += "/d\(level)"
            store.addDirectory(deep)
        }
        store.addFile("\(deep)/deep.jpg", size: 1_000_000)
        let pixels = FakePixels([:])
        let result = await finder(store, pixels).find(roots: [home.appending(path: "Pictures")], minSize: 1)
        XCTAssertTrue(result.groups.isEmpty)
        XCTAssertTrue(pixels.readPaths.isEmpty)
    }

    /// A 9×8 picture whose dHash is `hash`: each pixel darker than the one before where the bit is set.
    private func picture(hash: UInt64) -> PixelBuffer {
        var pixels: [UInt8] = []
        for row in 0..<8 {
            var value = 128
            for column in 0..<9 {
                pixels += [UInt8(value), UInt8(value), UInt8(value), 255]
                value += hash >> UInt64(row * 8 + column) & 1 == 1 ? -10 : 10
            }
        }
        return PixelBuffer(pixels: pixels, width: 9, height: 8)
    }

    /// The groups, as lists of hashes, when the files a, b, c… hold pictures with `hashes` in turn.
    private func groupedHashes(_ hashes: [UInt64]) async -> [[UInt64]] {
        let store = MockFileStore()
        var buffers: [String: PixelBuffer] = [:]
        for (index, hash) in hashes.enumerated() {
            let path = "/Users/test/Pictures/\(1000 + index).jpg"
            store.addFile(path, size: 1_000_000)
            buffers[path] = picture(hash: hash)
        }
        let result = await finder(store, FakePixels(buffers)).find(roots: [], minSize: 1)
        return result.groups
            .map { group in group.photos.compactMap { UInt64($0.hash, radix: 16) }.sorted() }
            .sorted { $0.lexicographicallyPrecedes($1) }
    }

    /// The whole answer for a small tree searched from two overlapping roots, so that a change in how
    /// the files are walked and read cannot change what is found or the order it is listed in.
    func testTheWholeAnswerForATreeOfPhotos() async {
        let store = MockFileStore()
        let root = "/Users/test/Pictures"
        let hashes: [String: UInt64] = [
            "\(root)/2025/z.jpg": 0, "\(root)/2025/b/a.jpg": 0b11, "\(root)/a.HEIC": 0,
            "\(root)/trip/m.png": 0xFFFF_0000, "\(root)/trip/n.png": 0xFFFF_0001, "\(root)/alone.jpg": 0xF0F0_F0F0_F0F0
        ]
        var buffers: [String: PixelBuffer] = [:]
        for (path, hash) in hashes {
            store.addFile(path, size: 1_000_000)
            buffers[path] = picture(hash: hash)
        }
        for path in ["\(root)/cloud/y.heic", "\(root)/cloud/c.heic", "\(root)/trip/x.dng", "\(root)/2025/broken.jpg"] {
            store.addFile(path, size: 1_000_000)
        }
        store.addFile("\(root)/a.mov", size: 2_000_000)
        let flags = FakeFlags(["\(root)/cloud/y.heic", "\(root)/cloud/c.heic"])

        let result = await finder(store, FakePixels(buffers), flags: flags)
            .find(roots: [URL(filePath: "\(root)/trip"), URL(filePath: root)], minSize: 1)

        func photo(_ path: String, hash: String, companion: String? = nil) -> SimilarPhoto {
            SimilarPhoto(
                path: path, size: 1_000_000, width: 9, height: 8, hash: hash,
                iCloudPlaceholder: false, livePhotoCompanion: companion
            )
        }
        func placeholder(_ path: String) -> SimilarPhoto {
            SimilarPhoto(path: path, size: 1_000_000, width: 0, height: 0, hash: "", iCloudPlaceholder: true)
        }
        XCTAssertEqual(result, SimilarPhotoResult(
            groups: [
                SimilarPhotoGroup(hash: "3", photos: [
                    photo("\(root)/2025/b/a.jpg", hash: "3"),
                    photo("\(root)/2025/z.jpg", hash: "0"),
                    photo("\(root)/a.HEIC", hash: "0", companion: "\(root)/a.mov")
                ]),
                SimilarPhotoGroup(hash: "ffff0000", photos: [
                    photo("\(root)/trip/m.png", hash: "ffff0000"), photo("\(root)/trip/n.png", hash: "ffff0001")
                ])
            ],
            placeholders: [placeholder("\(root)/cloud/c.heic"), placeholder("\(root)/cloud/y.heic")],
            warnings: [
                "Skipped \(root)/2025/broken.jpg: unsupported or corrupt image",
                "Skipped \(root)/trip/x.dng: unsupported or corrupt image"
            ]
        ))
    }

    func testAChainOfLookalikesIsNotOneGroup() async {
        // a–b and b–c are 3 bits apart, a–c 6: more than the 5 that make two photos similar.
        let groups = await groupedHashes([0, 0b111, 0b111111])

        XCTAssertEqual(groups, [[0, 0b111]])
    }

    func testEveryPairOfAGroupIsSimilarWhateverTheOrderOfTheFiles() async {
        // A walk in which every step is two bits: long chains of neighbours.
        var hashes: [UInt64] = (0...20).map { (1 << UInt64($0 * 2)) - 1 }
        hashes += [1, 0b1011, 1 << 40, 1 << 40, 0xFF00]

        let inOrder = await groupedHashes(hashes)

        for group in inOrder {
            for first in group {
                XCTAssertTrue(group.allSatisfy { ImageHashing.hammingDistance(first, $0) <= 5 }, "\(group)")
            }
        }
        for order in [hashes.reversed(), hashes.sorted { $0 % 7 < $1 % 7 }, Array(hashes[9...] + hashes[..<9])] {
            let shuffled = await groupedHashes(order)
            XCTAssertEqual(shuffled, inOrder)
        }
    }

    func testPhotoLibrariesAreNeverOpened() async throws {
        let store = MockFileStore()
        let library = "/Users/test/Pictures/Photos Library.photoslibrary"
        let inside = [
            "\(library)/originals/0/a.heic", "\(library)/Masters/b.heic",
            "/Users/test/Pictures/Old/iPhoto Library.migratedphotolibrary/Masters/c.heic"
        ]
        let outside = ["/Users/test/Pictures/x.heic", "/Users/test/Pictures/y.heic"]
        for path in inside + outside { store.addFile(path, size: 2_000_000) }
        let pixels = FakePixels(Dictionary(uniqueKeysWithValues: (inside + outside).map { ($0, scene()) }))
        let finder = finder(store, pixels)

        let byDefault = await finder.find(roots: [], minSize: 1)
        XCTAssertEqual(byDefault.groups.map { $0.photos.map(\.path) }, [outside])
        XCTAssertEqual(pixels.readPaths.sorted(), outside, "a file moved out of a library would damage it")

        let asRoot = await finder.find(roots: [URL(filePath: library)], minSize: 1)
        XCTAssertEqual(asRoot, SimilarPhotoResult(), "not even when asked for by name")
    }
}

extension SimilarPhotoFinderTests {
    func testACancelledSearchDecodesNothingMore() async {
        let store = MockFileStore()
        for index in 100..<200 { store.addFile("/Users/test/Pictures/\(index).jpg", size: 1_000_000) }
        let running = RunningTask()
        let pixels = FakePixels([:], onRead: { running.cancel() })
        let finder = finder(store, pixels)
        let result = Mutex<SimilarPhotoResult?>(nil)

        await running.run {
            let found = await finder.find(roots: [], minSize: 1)
            result.withLock { $0 = found }
        }

        // Each thread may have been inside a photo of its own when the first one was cancelled.
        XCTAssertLessThanOrEqual(pixels.readPaths.count, ProcessInfo.processInfo.activeProcessorCount)
        XCTAssertEqual(result.withLock { $0 }, SimilarPhotoResult(), "half a search is not a result")
    }

    func testACancelledSearchStopsWalking() async {
        let store = MockFileStore()
        for name in ["a", "b", "c"] { store.addFile("/Users/test/Pictures/\(name)/notes.txt", size: 1) }
        let running = RunningTask()
        let fileSystem = CancellingFileSystem(base: store, onList: { running.cancel() })
        let finder = SimilarPhotoFinder(
            fileSystem: fileSystem, pixels: FakePixels([:]), flags: FakeFlags(), ignore: IgnoreList(), homeDirectory: home
        )

        await running.run { _ = await finder.find(roots: [], minSize: 1) }

        XCTAssertEqual(fileSystem.listings, 1)
    }
}

/// Tells of every folder listed and records which entries are asked about.
private final class CancellingFileSystem: FileSystemProviding {
    private let base: MockFileStore
    private let count = Mutex(0)
    private let onList: @Sendable () -> Void

    init(base: MockFileStore, onList: @escaping @Sendable () -> Void) {
        self.base = base
        self.onList = onList
    }

    var listings: Int { count.withLock { $0 } }
    /// The paths whose attributes were read.
    var asked: [String] { paths.withLock { $0 } }
    private let paths = Mutex<[String]>([])

    func contentsOfDirectory(at url: URL) throws -> [URL] {
        count.withLock { $0 += 1 }
        onList()
        return try base.contentsOfDirectory(at: url)
    }

    func attributes(of url: URL) throws -> FileAttributes {
        paths.withLock { $0.append(PathMath.path(of: url)) }
        return try base.attributes(of: url)
    }
    func data(contentsOf url: URL) throws -> Data { try base.data(contentsOf: url) }
    func readChunks(of url: URL, size: Int, _ body: (Data) throws -> Void) throws {
        try base.readChunks(of: url, size: size, body)
    }
    func identity(of url: URL) throws -> FileIdentity? { try base.identity(of: url) }
}

/// A task that fakes can cancel from whatever thread calls them.
private final class RunningTask: Sendable {
    private let task = Mutex<Task<Void, Never>?>(nil)

    /// Runs `body` as a task that `cancel` reaches from its first step on.
    func run(_ body: @escaping @Sendable () async -> Void) async {
        let (start, signal) = AsyncStream.makeStream(of: Void.self)
        let running = Task {
            for await _ in start {}
            await body()
        }
        task.withLock { $0 = running }
        signal.finish()
        await running.value
    }

    func cancel() {
        task.withLock { $0?.cancel() }
    }
}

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
