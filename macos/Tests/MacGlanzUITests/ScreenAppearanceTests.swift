// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import MacGlanzCore
import SwiftUI
import XCTest
@testable import MacGlanzUI

/// Screen appearance without external dependencies and without pixel goldens (owner decision,
/// 2026-12-18): each screen is rendered offscreen in light and dark, and the test checks stable
/// properties only — the render is not empty, the appearance really changes the background, and
/// the content fits the smallest window. Fonts and antialiasing differ between macOS versions,
/// so exact images are never compared.
@MainActor
final class ScreenAppearanceTests: XCTestCase {
    /// The smallest window RootView allows (820 × 560) minus nothing: screens must fit it.
    private let minimumWindow = CGSize(width: 820, height: 560)

    // MARK: - Rendering

    private struct Rendered {
        let rep: NSBitmapImageRep

        /// Mean perceived brightness of all pixels, 0 (black) … 1 (white).
        var brightness: Double {
            var total = 0.0
            var count = 0
            for row in stride(from: 0, to: rep.pixelsHigh, by: 4) {
                for column in stride(from: 0, to: rep.pixelsWide, by: 4) {
                    guard let color = rep.colorAt(x: column, y: row)?.usingColorSpace(.sRGB) else { continue }
                    total += 0.2126 * color.redComponent + 0.7152 * color.greenComponent + 0.0722 * color.blueComponent
                    count += 1
                }
            }
            return count == 0 ? 0 : total / Double(count)
        }

        func data() -> Data { rep.representation(using: .png, properties: [:]) ?? Data() }
    }

    private func render(_ view: some View, size: CGSize? = nil, dark: Bool) throws -> Rendered {
        // An offscreen hosting view has no window background, so the screen gets the real
        // window colour painted behind it; otherwise the transparent pixels would dominate.
        let host = NSHostingView(
            rootView: view
                .environment(\.colorScheme, dark ? .dark : .light)
                .background(Color(nsColor: .windowBackgroundColor))
        )
        host.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let fitting = host.fittingSize
        host.frame = CGRect(
            origin: .zero,
            size: size ?? CGSize(width: max(minimumWindow.width, fitting.width),
                                height: max(minimumWindow.height, fitting.height))
        )
        host.layoutSubtreeIfNeeded()
        let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        return Rendered(rep: rep)
    }

    /// Renders one screen in both appearances and checks the shared, version-stable properties.
    private func assertRendersInBothAppearances(
        _ name: String, _ view: some View, size: CGSize? = nil, file: StaticString = #filePath, line: UInt = #line
    ) throws {
        let light = try render(view, size: size, dark: false)
        let dark = try render(view, size: size, dark: true)

        XCTAssertGreaterThan(light.rep.pixelsWide, 0, "\(name): empty light render", file: file, line: line)
        XCTAssertGreaterThan(light.rep.pixelsHigh, 0, "\(name): empty light render", file: file, line: line)
        XCTAssertGreaterThan(light.brightness, dark.brightness,
                             "\(name): the dark appearance should have a darker background", file: file, line: line)
    }

    // MARK: - Screens

    func testAboutViewRendersInBothAppearances() throws {
        try assertRendersInBothAppearances("About", AboutView(metadata: Self.metadata))
    }

    /// SPEC-000 CON-09: the About panel differs between editions because the donation link is
    /// hidden in the App Store edition; GitHub stays in both.
    func testAboutViewShowsTheSupportLinkOnlyInTheRegularEdition() throws {
        let regular = try render(AboutView(metadata: Self.metadata(supportURL: AppMetadata.defaultSupportURL)), dark: false)
        let appStore = try render(AboutView(metadata: Self.metadata(supportURL: nil)), dark: false)

        XCTAssertNotEqual(regular.data(), appStore.data())
    }

    /// The App Store edition shows its own terms in place of the GPL line.
    func testAboutViewRendersTheAppStoreTerms() throws {
        let appStore = Self.metadata(supportURL: nil, licenseLine: nil)

        try assertRendersInBothAppearances("About (App Store)", AboutView(metadata: appStore))
    }

    func testFolderWelcomeViewRendersInBothAppearances() throws {
        let model = try JunkFixture().makeModel()

        try assertRendersInBothAppearances("FolderWelcome", FolderWelcomeView().appModels(model))
    }

    func testSmartScanViewRendersInBothAppearances() throws {
        let model = try JunkFixture().makeModel()

        try assertRendersInBothAppearances("SmartScan", SmartScanView().appModels(model))
    }

    func testSettingsViewRendersInBothAppearances() throws {
        let model = try JunkFixture().makeModel()

        try assertRendersInBothAppearances("Settings", SettingsView().appModels(model))
    }

    func testFolderWelcomeViewFitsTheMinimumWindow() throws {
        let model = try JunkFixture().makeModel()
        let host = NSHostingView(rootView: FolderWelcomeView().appModels(model))

        XCTAssertLessThanOrEqual(host.fittingSize.width, minimumWindow.width)
        XCTAssertLessThanOrEqual(host.fittingSize.height, minimumWindow.height)
    }

    // MARK: - Helpers

    private static let metadata = AppMetadata(
        name: "MacGlanz", version: "1.2.3", build: nil,
        copyrightLine: "Copyright © 2026 Ilia Bulychov glanz@aistra.dev",
        supportURL: AppMetadata.defaultSupportURL
    )

    private static func metadata(supportURL: URL?,
                                 licenseLine: String? = AppMetadata.defaultLicenseLine) -> AppMetadata {
        AppMetadata(
            name: "MacGlanz", version: "1.2.3", build: nil,
            copyrightLine: "Copyright © 2026 Ilia Bulychov glanz@aistra.dev",
            supportURL: supportURL,
            licenseLine: licenseLine
        )
    }
}
