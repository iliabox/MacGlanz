// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import XCTest
@testable import MacGlanzUI

/// The app icon resources (owner decision, 2026-12-16): light and dark variants bundled with
/// MacGlanzUI at 1024 × 1024, plus the monochrome menu bar glyph as a template image.
final class AppIconTests: XCTestCase {
    @MainActor func testAppIconIsBundledAt1024Points() throws {
        let icon = try XCTUnwrap(AppIcon.image())

        XCTAssertEqual(icon.size.width, 1024)
        XCTAssertEqual(icon.size.height, 1024)
    }

    func testBothAppearanceVariantsAreBundledAt1024Points() throws {
        for dark in [false, true] {
            let icon = try XCTUnwrap(AppIcon.image(dark: dark))

            XCTAssertEqual(icon.size.width, 1024)
            XCTAssertEqual(icon.size.height, 1024)
        }
    }

    func testLightAndDarkVariantsAreDistinct() throws {
        let light = try XCTUnwrap(AppIcon.image(dark: false)).tiffRepresentation
        let dark = try XCTUnwrap(AppIcon.image(dark: true)).tiffRepresentation

        XCTAssertNotEqual(light, dark)
    }

    func testMenuBarIconIsBundledAsTemplateImage() throws {
        let icon = try XCTUnwrap(AppIcon.menuBarImage())

        XCTAssertTrue(icon.isTemplate)
        XCTAssertEqual(icon.size.width, 30)
        XCTAssertEqual(icon.size.height, 18)
    }
}
