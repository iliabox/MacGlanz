// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import XCTest

final class PathMathTests: XCTestCase {
    private let home = URL(filePath: "/Users/test", directoryHint: .isDirectory)

    func testPathsInsideTheHomeFolderAreShownWithTilde() {
        let url = URL(filePath: "/Users/test/Library/Caches/app")
        XCTAssertEqual(PathMath.abbreviatingHome(url, homeDirectory: home), "~/Library/Caches/app")
        XCTAssertEqual(PathMath.abbreviatingHome(home, homeDirectory: home), "~")
    }

    func testPathsOutsideTheHomeFolderStayAbsolute() {
        XCTAssertEqual(PathMath.abbreviatingHome(URL(filePath: "/Library/Logs/x"), homeDirectory: home), "/Library/Logs/x")
        XCTAssertEqual(PathMath.abbreviatingHome(URL(filePath: "/Users/tester/a"), homeDirectory: home), "/Users/tester/a")
    }
}
