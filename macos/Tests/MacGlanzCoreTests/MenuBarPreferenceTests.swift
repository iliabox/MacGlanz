// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import MacGlanzCore
import TestingUtilities
import XCTest

/// SPEC-010 owner decision 4A: the menu bar item is off until the person turns it on.
final class MenuBarPreferenceTests: XCTestCase {
    func testOffByDefaultAndRemembered() {
        let values = InMemoryPreferenceValues()
        XCTAssertFalse(DefaultsPreferencesStore(values: values).showsMenuBarItem)

        DefaultsPreferencesStore(values: values).setShowsMenuBarItem(true)

        XCTAssertTrue(DefaultsPreferencesStore(values: values).showsMenuBarItem)
    }
}

/// SPEC-001 REQ-SAF-06 with owner decision 4A: the Shredder is off until turned on in Settings.
final class ShredderPreferenceTests: XCTestCase {
    func testOffByDefaultAndRemembered() {
        let values = InMemoryPreferenceValues()
        XCTAssertFalse(DefaultsPreferencesStore(values: values).allowsShredding)

        DefaultsPreferencesStore(values: values).setAllowsShredding(true)

        XCTAssertTrue(DefaultsPreferencesStore(values: values).allowsShredding)
    }
}
