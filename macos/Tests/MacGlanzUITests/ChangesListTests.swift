// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import MacGlanzCore
import SwiftUI
import TestingUtilities
import XCTest
@testable import MacGlanzUI

/// Two snapshots can differ by tens of thousands of files. Changes must build only the rows near
/// the screen: building all of them froze the window.
@MainActor
final class ChangesListTests: XCTestCase {
    func testAHugeDifferenceBuildsOnlyTheRowsNearTheScreen() async throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let older = DiskSnapshot(takenAt: now - 86_400, entries: [])
        let entries = (0..<2_000).map { PathSize(path: "/Users/test/Downloads/file-\(10_000 + $0)", size: 5_000) }
        let model = try JunkFixture(snapshotStore: InMemorySnapshotStore([DiskSnapshot(takenAt: now, entries: entries), older]))
            .makeModel()
        await model.diskHistory.loadDiskHistory()

        let host = NSHostingView(rootView: ChangesView().appModels(model))
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 820, height: 560),
            styleMask: [.borderless], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.close() }
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(200))
        host.layoutSubtreeIfNeeded()

        // Every built row brings layers of its own.
        let built = layers(in: host.layer)
        XCTAssertGreaterThan(built, 10, "the screen shows no rows")
        XCTAssertLessThan(built, 500, "rows far off screen were built too")
    }

    private func layers(in layer: CALayer?) -> Int {
        guard let layer else { return 0 }
        return 1 + (layer.sublayers ?? []).reduce(0) { $0 + layers(in: $1) }
    }
}
