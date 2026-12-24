// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import XCTest

/// SPEC-017 REQ-PHO-02: the hash functions are pure over synthetic pixel buffers — no real
/// images on disk. Same scene at different resolutions → same group; unrelated → not.
final class ImageHashingTests: XCTestCase {
    /// A synthetic RGBA buffer of a simple scene: a bright square on a dark background,
    /// rendered at the given size (the scene scales with the buffer, like a resized photo).
    private func scene(width: Int, height: Int) -> [UInt8] {
        var pixels = [UInt8](repeating: 20, count: width * height * 4)
        for rowPix in height / 4..<(3 * height / 4) {
            for colPix in width / 4..<(3 * width / 4) {
                let offset = (rowPix * width + colPix) * 4
                pixels[offset] = 240
                pixels[offset + 1] = 240
                pixels[offset + 2] = 240
            }
        }
        // Alpha channel.
        for index in stride(from: 3, to: pixels.count, by: 4) { pixels[index] = 255 }
        return pixels
    }

    /// A different scene: a bright vertical bar.
    private func otherScene(width: Int, height: Int) -> [UInt8] {
        var pixels = [UInt8](repeating: 20, count: width * height * 4)
        for rowPix in 0..<height {
            for colPix in width / 3..<(2 * width / 3) {
                let offset = (rowPix * width + colPix) * 4
                pixels[offset] = 240
                pixels[offset + 1] = 240
                pixels[offset + 2] = 240
            }
        }
        for index in stride(from: 3, to: pixels.count, by: 4) { pixels[index] = 255 }
        return pixels
    }

    func testDHashGroupsTheSameSceneAtDifferentSizes() {
        let small = ImageHashing.dhash(scene(width: 64, height: 64), width: 64, height: 64)
        let large = ImageHashing.dhash(scene(width: 512, height: 384), width: 512, height: 384)
        XCTAssertEqual(small, large, "the same scene at another resolution must hash identically")
    }

    func testDHashSeparatesUnrelatedPhotos() {
        let first = ImageHashing.dhash(scene(width: 128, height: 128), width: 128, height: 128)
        let second = ImageHashing.dhash(otherScene(width: 128, height: 128), width: 128, height: 128)
        XCTAssertGreaterThan(ImageHashing.hammingDistance(first, second), 5, "unrelated scenes must not group (default distance 5)")
    }

    func testPHashIsStricterThanDHash() {
        // A mild edit (a small bright dot) that dHash tolerates but pHash notices.
        var edited = scene(width: 128, height: 128)
        for rowPix in 60..<68 {
            for colPix in 60..<68 {
                let offset = (rowPix * 128 + colPix) * 4
                edited[offset] = 255
                edited[offset + 1] = 0
                edited[offset + 2] = 0
            }
        }
        let original = ImageHashing.dhash(scene(width: 128, height: 128), width: 128, height: 128)
        let editedD = ImageHashing.dhash(edited, width: 128, height: 128)
        let editedP = ImageHashing.phash(edited, width: 128, height: 128)
        let originalP = ImageHashing.phash(scene(width: 128, height: 128), width: 128, height: 128)
        XCTAssertLessThanOrEqual(ImageHashing.hammingDistance(original, editedD), 5, "dHash tolerates the mild edit")
        XCTAssertGreaterThan(ImageHashing.hammingDistance(originalP, editedP), 0, "pHash notices the edit (stricter)")
        XCTAssertEqual(ImageHashing.hammingDistance(originalP, originalP), 0)
    }

    func testHammingDistance() {
        XCTAssertEqual(ImageHashing.hammingDistance(0, 0), 0)
        XCTAssertEqual(ImageHashing.hammingDistance(0b1010, 0b0101), 4)
        XCTAssertEqual(ImageHashing.hammingDistance(UInt64.max, 0), 64)
    }

    func testNeighboursAreExactlyThoseOfAFullComparison() {
        var random = SeededNumbers(state: 2026)
        // Clusters a few bits apart, so that there are pairs on both sides of every distance.
        var hashes: [UInt64] = []
        for _ in 0..<60 {
            let base = UInt64.random(in: .min ... .max, using: &random)
            for flips in 0..<12 {
                hashes.append((0..<flips).reduce(base) { hash, _ in hash ^ (1 << UInt64.random(in: 0..<64, using: &random)) })
            }
        }
        hashes += [0, 0, 0, 1, 3, .max, .max]

        for maxDistance in [0, 3, 5, 8, 63, 64] {
            let expected = hashes.indices.map { first in
                hashes.indices.filter { second in
                    first != second && ImageHashing.hammingDistance(hashes[first], hashes[second]) <= maxDistance
                }
            }
            XCTAssertEqual(ImageHashing.neighbours(hashes, maxDistance: maxDistance), expected, "within \(maxDistance)")
        }
    }

    func testACancelledComparisonStops() async {
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return ImageHashing.neighbours([7, 7, 7], maxDistance: 5)
        }
        let neighbours = await task.value
        XCTAssertEqual(neighbours, [[], [], []])
    }
}

/// SplitMix64: the same numbers on every run.
private struct SeededNumbers: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}
