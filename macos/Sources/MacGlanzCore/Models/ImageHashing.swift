// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Perceptual image hashes as pure functions over an RGBA pixel buffer (SPEC-017 §5): no image
/// framework is involved, so tests run on synthetic in-memory buffers. dHash is the default,
/// pHash the stricter opt-in (owner decision 2026-12-15).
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
        var xor = leftHash ^ rightHash
        var distance = 0
        while xor != 0 {
            distance += Int(xor & 1)
            xor >>= 1
        }
        return distance
    }

    /// Box-samples the RGBA buffer to a `columns`×`rows` grayscale grid (luma weights).
    private static func grayscale(
        _ pixels: [UInt8], width: Int, height: Int, columns: Int, rows: Int
    ) -> [Int] {
        var grid = [Int](repeating: 0, count: columns * rows)
        guard width > 0, height > 0, pixels.count >= width * height * 4 else { return grid }
        for rowIndex in 0..<rows {
            for columnIndex in 0..<columns {
                let xStart = columnIndex * width / columns
                let xEnd = max(xStart + 1, (columnIndex + 1) * width / columns)
                let yStart = rowIndex * height / rows
                let yEnd = max(yStart + 1, (rowIndex + 1) * height / rows)
                var sum = 0
                var count = 0
                for rowPix in yStart..<min(yEnd, height) {
                    for colPix in xStart..<min(xEnd, width) {
                        let offset = (rowPix * width + colPix) * 4
                        sum += (Int(pixels[offset]) * 299 + Int(pixels[offset + 1]) * 587 + Int(pixels[offset + 2]) * 114) / 1000
                        count += 1
                    }
                }
                grid[rowIndex * columns + columnIndex] = count > 0 ? sum / count : 0
            }
        }
        return grid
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
