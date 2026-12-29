// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Perceptual image hashes as pure functions over an RGBA pixel buffer (SPEC-017 §5): no image
/// framework is involved, so tests run on synthetic in-memory buffers. dHash is the default,
/// pHash the stricter opt-in.
public enum ImageHashing {
    /// dHash: downscale to 9×8 grayscale, set a bit when a pixel is brighter than its right
    /// neighbour → 64 bits. Robust to resizing, mild edits and compression.
    public static func dhash(_ pixels: [UInt8], width: Int, height: Int) -> UInt64 {
        let gray = grayscale(pixels, width: width, height: height, columns: 9, rows: 8)
        var hash: UInt64 = 0
        for rowIndex in 0..<8 {
            for columnIndex in 0..<8
                where gray[rowIndex * 9 + columnIndex] > gray[rowIndex * 9 + columnIndex + 1] {
                hash |= 1 << (rowIndex * 8 + columnIndex)
            }
        }
        return hash
    }

    /// pHash: downscale to 32×32 grayscale, DCT-II, keep the low 8×8 coefficients, set a bit when
    /// a coefficient is above the median → 64 bits. Stricter than dHash against edits.
    public static func phash(_ pixels: [UInt8], width: Int, height: Int) -> UInt64 {
        let gray = grayscale(pixels, width: width, height: height, columns: 32, rows: 32)
        let coefficients = dct2D(gray, size: 32)
        var low: [Double] = []
        for rowIndex in 0..<8 {
            for columnIndex in 0..<8 {
                low.append(coefficients[rowIndex * 32 + columnIndex])
            }
        }
        let median = low.sorted()[low.count / 2]
        var hash: UInt64 = 0
        for (index, coefficient) in low.enumerated() where coefficient > median {
            hash |= 1 << index
        }
        return hash
    }

    /// Hamming distance between two 64-bit hashes.
    public static func hammingDistance(_ leftHash: UInt64, _ rightHash: UInt64) -> Int {
        (leftHash ^ rightHash).nonzeroBitCount
    }

    /// For each hash, the indices of the others within `maxDistance` of it, in ascending order.
    ///
    /// The bits are cut into `maxDistance` + 1 bands. Two hashes that differ in at most `maxDistance`
    /// bits leave one band untouched, so only hashes that agree on a whole band are compared. Flat
    /// pictures agree on most bands; when that would cost more than comparing every pair once, every
    /// pair is compared once. A cancelled task gets no neighbours at all.
    public static func neighbours(_ hashes: [UInt64], maxDistance: Int) -> [[Int]] {
        var masks = bandMasks(maxDistance: maxDistance)
        var bands = masks.map { mask in Array(Dictionary(grouping: hashes.indices, by: { hashes[$0] & mask }).values) }
        let comparisons = bands.joined().reduce(0) { $0 + $1.count * ($1.count - 1) / 2 }
        if comparisons > hashes.count * (hashes.count - 1) / 2 {
            (masks, bands) = ([0], [[Array(hashes.indices)]])
        }
        var found = hashes.map { _ in [Int]() }
        for (band, buckets) in bands.enumerated() {
            for bucket in buckets {
                let values = bucket.map { hashes[$0] }
                for first in values.indices {
                    if Task.isCancelled { return hashes.map { _ in [] } }
                    let value = values[first]
                    for second in (first + 1)..<values.count where (value ^ values[second]).nonzeroBitCount <= maxDistance {
                        // A pair that shares an earlier band too was already met there.
                        let difference = value ^ values[second]
                        if masks[..<band].contains(where: { difference & $0 == 0 }) { continue }
                        found[bucket[first]].append(bucket[second])
                        found[bucket[second]].append(bucket[first])
                    }
                }
            }
        }
        return found.map { $0.sorted() }
    }

    /// Splits distinct hashes into clusters in which every two are within `maxDistance`, so that a
    /// chain of lookalikes never joins the two ends. Returns indices into `hashes`; each index is in
    /// exactly one cluster. The closest pairs are joined first and ties go by hash value, so the
    /// order of `hashes` does not change what ends up together. A cancelled task joins nothing.
    public static func clusters(_ hashes: [UInt64], maxDistance: Int) -> [[Int]] {
        let order = hashes.indices.sorted { hashes[$0] < hashes[$1] }
        let sorted = order.map { hashes[$0] }
        let near = neighbours(sorted, maxDistance: maxDistance)
        let nearSets = near.map(Set.init)
        var cluster = Array(sorted.indices)
        var members = sorted.indices.map { [$0] }
        for distance in stride(from: 1, through: min(maxDistance, 64), by: 1) {
            for first in sorted.indices {
                if Task.isCancelled { return hashes.indices.map { [$0] } }
                for second in near[first]
                    where second > first && hammingDistance(sorted[first], sorted[second]) == distance {
                    let (into, from) = (cluster[first], cluster[second])
                    guard into != from,
                          members[into].allSatisfy({ member in members[from].allSatisfy(nearSets[member].contains) })
                    else { continue }
                    for member in members[from] { cluster[member] = into }
                    members[into] += members[from]
                    members[from] = []
                }
            }
        }
        return members.filter { !$0.isEmpty }.map { $0.map { order[$0] } }
    }

    /// `maxDistance` + 1 runs of neighbouring bits that together make the 64. From 64 on, every
    /// pair is near, and the one empty band puts all of them together.
    private static func bandMasks(maxDistance: Int) -> [UInt64] {
        guard maxDistance < 64 else { return [0] }
        let count = max(0, maxDistance) + 1
        return (0..<count).map { band in
            let start = band * 64 / count
            let width = (band + 1) * 64 / count - start
            return (UInt64.max >> (64 - width)) << start
        }
    }

    /// Box-samples the RGBA buffer to a `columns`×`rows` grayscale grid (luma weights).
    private static func grayscale(
        _ pixels: [UInt8], width: Int, height: Int, columns: Int, rows: Int
    ) -> [Int] {
        var grid = [Int](repeating: 0, count: columns * rows)
        guard width > 0, height > 0, pixels.count >= width * height * 4 else { return grid }
        // Unchecked access and arithmetic: this loop runs for every pixel of every photo.
        pixels.withUnsafeBufferPointer { bytes in
            for rowIndex in 0..<rows {
                let yStart = rowIndex * height / rows
                let yEnd = min(max(yStart + 1, (rowIndex + 1) * height / rows), height)
                for columnIndex in 0..<columns {
                    let xStart = columnIndex * width / columns
                    let xEnd = min(max(xStart + 1, (columnIndex + 1) * width / columns), width)
                    var sum = 0
                    for row in yStart..<yEnd {
                        sum &+= lumaSum(bytes, from: (row &* width &+ xStart) &* 4, count: xEnd - xStart)
                    }
                    let count = (xEnd - xStart) * (yEnd - yStart)
                    grid[rowIndex * columns + columnIndex] = count > 0 ? sum / count : 0
                }
            }
        }
        return grid
    }

    /// The lumas of `count` RGBA pixels from byte `start` added up, each rounded down on its own.
    private static func lumaSum(_ bytes: UnsafeBufferPointer<UInt8>, from start: Int, count: Int) -> Int {
        var sum: UInt32 = 0
        var offset = start
        for _ in 0..<count {
            let red = UInt32(bytes[offset]) &* 299
            let green = UInt32(bytes[offset &+ 1]) &* 587
            let blue = UInt32(bytes[offset &+ 2]) &* 114
            sum &+= (red &+ green &+ blue) / 1000
            offset &+= 4
        }
        return Int(sum)
    }

    /// 2-D DCT-II of a `size`×`size` grid, returned row-major.
    private static func dct2D(_ grid: [Int], size: Int) -> [Double] {
        var output = [Double](repeating: 0, count: size * size)
        for freqU in 0..<size {
            for freqV in 0..<size {
                var sum = 0.0
                for rowPix in 0..<size {
                    for colPix in 0..<size {
                        let angle = Double.pi / Double(size)
                        sum += Double(grid[rowPix * size + colPix])
                            * cos((Double(colPix) + 0.5) * Double(freqU) * angle)
                            * cos((Double(rowPix) + 0.5) * Double(freqV) * angle)
                    }
                }
                let weightU = freqU == 0 ? 1.0 / sqrt(2.0) : 1.0
                let weightV = freqV == 0 ? 1.0 / sqrt(2.0) : 1.0
                output[freqV * size + freqU] = 0.25 * weightU * weightV * sum
            }
        }
        return output
    }
}
