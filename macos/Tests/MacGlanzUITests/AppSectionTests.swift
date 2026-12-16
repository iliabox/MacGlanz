// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import XCTest
@testable import MacGlanzUI

final class AppSectionTests: XCTestCase {
    func testSidebarListsAllTenModulesInOrder() {
        XCTAssertEqual(
            AppSection.allCases,
            [.smartScan, .cleanup, .storage, .cloud, .applications, .performance, .privacy, .history, .changes, .settings]
        )
    }

    func testEverySectionHasTitleAndSymbol() {
        for section in AppSection.allCases {
            XCTAssertFalse(section.title.isEmpty, "\(section) has no title")
            XCTAssertFalse(section.symbol.isEmpty, "\(section) has no SF Symbol")
        }
    }

    func testEveryGroupHasAtLeastOneSection() {
        for group in SidebarGroup.allCases {
            XCTAssertTrue(AppSection.allCases.contains { $0.group == group }, "\(group) is empty")
        }
    }

    func testModulesWithoutScreensExplainWhatComesNext() {
        for section in [AppSection.performance, .privacy] {
            XCTAssertFalse(section.placeholderText.isEmpty, "\(section) needs placeholder text")
        }
    }
}
