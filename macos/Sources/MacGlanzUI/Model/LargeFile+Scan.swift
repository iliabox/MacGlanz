// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import UniformTypeIdentifiers

/// A row of the Large Files table made from a scan result (SPEC-005).
extension LargeFile {
    static func id(for item: ScanItem) -> String {
        item.id.uuidString
    }

    init(item: ScanItem, homeDirectory: URL, oldBefore: Date) {
        let type = UTType(filenameExtension: item.path.pathExtension)
        self.init(
            id: Self.id(for: item),
            name: item.path.lastPathComponent,
            location: PathMath.abbreviatingHome(item.path.deletingLastPathComponent(), homeDirectory: homeDirectory),
            kind: type?.localizedDescription ?? loc("Document"),
            symbol: Self.symbol(for: type),
            modifiedAt: item.modifiedAt ?? item.discoveredAt,
            size: item.sizeOnDisk,
            isOld: item.modifiedAt.map { $0 < oldBefore } ?? false,
            freeable: item.size
        )
    }

    /// SF Symbol for the file's kind.
    static func symbol(for type: UTType?) -> String {
        guard let type else { return "doc" }
        let symbols: [(UTType, String)] = [
            (.movie, "film"), (.audio, "waveform"), (.image, "photo"), (.archive, "doc.zipper"),
            (.diskImage, "externaldrive"), (.package, "shippingbox"), (.bundle, "shippingbox")
        ]
        return symbols.first { type.conforms(to: $0.0) }?.1 ?? "doc"
    }
}
