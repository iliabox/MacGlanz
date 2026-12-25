// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import MacGlanzCore
import SwiftUI
import XCTest
@testable import MacGlanzUI

/// A category can hold thousands of files (temporary files, caches). Opening its review must
/// build only the rows near the screen: building all of them froze the window.
@MainActor
final class JunkReviewListTests: XCTestCase {
    func testAHugeCategoryBuildsOnlyTheRowsNearTheScreen() async throws {
        let items = (0..<2_000).map {
            JunkFixture.item("/Users/test/Library/Developer/Xcode/DerivedData/file-\($0)", 1_000, "xcode.derived-data")
        }
        let model = try JunkFixture(items: items).makeModel()
        await model.smartScan.scan()

        // The same nesting as System Junk: the list sits in a stack inside a scroll view.
        let host = NSHostingView(
            rootView: ScrollView {
                VStack {
                    JunkReviewList(categoryID: "xcode")
                }
            }
            .appModels(model)
        )
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 820, height: 560),
            styleMask: [.titled], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.close() }
        host.layoutSubtreeIfNeeded()

        // Every built row brings at least one AppKit view of its own.
        let built = views(in: host)
        XCTAssertGreaterThan(built, 10, "the review shows no rows")
        XCTAssertLessThan(built, 500, "rows far off screen were built too")
    }

    private func views(in view: NSView) -> Int {
        1 + view.subviews.reduce(0) { $0 + views(in: $1) }
    }
}
