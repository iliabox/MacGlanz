// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import ImageIO
import CoreGraphics
import MacGlanzCore

/// Decodes an image file to an RGBA buffer through ImageIO/CoreGraphics (SPEC-017 REQ-PHO-05):
/// HEIC/HEIF, JPEG, PNG and common RAW formats are supported by the system; anything else or a
/// corrupt file returns nil and the finder skips it with a warning. Read-only.
public struct ImageIOPixelReader: ImagePixelReading {
    public init() {}

    public func pixels(of url: URL) -> PixelBuffer? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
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
