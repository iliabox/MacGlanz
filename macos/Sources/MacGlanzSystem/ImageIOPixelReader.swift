// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import ImageIO
import CoreGraphics
import UniformTypeIdentifiers
import MacGlanzCore

/// Decodes an image file to an RGBA buffer through ImageIO/CoreGraphics (SPEC-017 REQ-PHO-05):
/// HEIC/HEIF, JPEG, PNG and common RAW formats are supported by the system; anything else or a
/// corrupt file returns nil and the finder skips it with a warning. Read-only.
public struct ImageIOPixelReader: ImagePixelReading {
    /// Measured while decoding: a JPEG or HEIC takes about 9 bytes for each pixel, the copy made
    /// here included, and a RAW file, which has to be developed first, about 45.
    private static let bytesPerPixel: Int64 = 12
    private static let bytesPerRawPixel: Int64 = 45

    /// Shared by everyone who reads through this reader, on whatever thread.
    private let budget = MemoryBudget(
        limit: min(Int64(ProcessInfo.processInfo.physicalMemory / 8), 4 << 30)
    )

    public init() {}

    public func pixels(of url: URL) -> PixelBuffer? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        // The pool goes before the budget is given back, and with it the decoded image.
        return budget.spend(Self.memory(toDecode: source)) { autoreleasepool { Self.decode(source) } }
    }

    private static func memory(toDecode source: CGImageSource) -> Int64 {
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let width = properties?[kCGImagePropertyPixelWidth] as? Int ?? 0
        let height = properties?[kCGImagePropertyPixelHeight] as? Int ?? 0
        let isRaw = CGImageSourceGetType(source).flatMap { UTType($0 as String) }?.conforms(to: .rawImage) == true
        return Int64(width) * Int64(height) * (isRaw ? bytesPerRawPixel : bytesPerPixel)
    }

    private static func decode(_ source: CGImageSource) -> PixelBuffer? {
        guard let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let context = CGContext(
                  data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
                  bytesPerRow: image.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard let data = context.data else { return nil }
        let count = image.width * image.height * 4
        let bytes = data.withMemoryRebound(to: UInt8.self, capacity: count) { pointer in
            Array(UnsafeBufferPointer(start: pointer, count: count))
        }
        return PixelBuffer(pixels: bytes, width: image.width, height: image.height)
    }
}
