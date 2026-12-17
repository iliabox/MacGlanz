// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import XCTest

/// The version is written in two places: the code and the Xcode project. They must not drift apart.
final class VersionTests: XCTestCase {
    func testTheXcodeProjectHasTheSameVersion() throws {
        var root = URL(filePath: #filePath)
        for _ in 0..<4 { root.deleteLastPathComponent() }
        let project = try String(contentsOf: root.appending(component: "project.yml"), encoding: .utf8)

        XCTAssertTrue(project.contains("MARKETING_VERSION: \(AppConstants.version)\n"), "update project.yml and AppConstants together")
    }
}
