// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import SwiftUI
import XCTest
@testable import MacGlanzUI

/// SPEC-024 REQ-SOL-05: a view takes its models from the environment, so one that is not put there
/// stops the app when the view appears. This draws every section of the window.
@MainActor
final class ScreenEnvironmentTests: XCTestCase {
    func testEverySectionFindsItsModels() async throws {
        let model = try JunkFixture().makeModel()
        await model.smartScan.scan()

        for section in AppSection.allCases {
            model.navigation.select(section)
            draw(DetailView().appModels(model))
        }
    }

    private func draw(_ view: some View) {
        let host = NSHostingView(rootView: view.frame(width: 900, height: 700))
        host.frame = CGRect(x: 0, y: 0, width: 900, height: 700)
        // The window is never shown; without one SwiftUI does not build the screen's content.
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.2))
        window.close()
    }
}
