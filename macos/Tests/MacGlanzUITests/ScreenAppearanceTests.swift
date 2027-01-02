// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import MacGlanzCore
import SwiftUI
import XCTest
@testable import MacGlanzUI

/// Screen appearance without external dependencies and without pixel goldens: each screen is
/// rendered offscreen in light and dark, and the test checks stable properties only — the screen
/// draws something on top of the window background, the appearance really changes that background,
/// and the content fits the smallest window. Fonts and antialiasing differ between macOS versions,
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

        /// Share of pixels, 0 … 1, that show something other than `background`, a render of the same
        /// size. A transparent pixel shows the background, so it does not count.
        func share(drawnOver background: Rendered) -> Double {
            var drawn = 0
            var count = 0
            for row in stride(from: 0, to: rep.pixelsHigh, by: 4) {
                for column in stride(from: 0, to: rep.pixelsWide, by: 4) {
                    count += 1
                    guard let top = rep.colorAt(x: column, y: row)?.usingColorSpace(.sRGB),
                          let under = background.rep.colorAt(x: column, y: row)?.usingColorSpace(.sRGB)
                    else { continue }
                    let change = max(abs(top.redComponent - under.redComponent),
                                     abs(top.greenComponent - under.greenComponent),
                                     abs(top.blueComponent - under.blueComponent)) * top.alphaComponent
                    if change > 0.005 { drawn += 1 }
                }
            }
            return count == 0 ? 0 : Double(drawn) / Double(count)
        }

        func data() -> Data { rep.representation(using: .png, properties: [:]) ?? Data() }
    }

    private func render(_ view: some View, size: CGSize? = nil, dark: Bool) throws -> Rendered {
        // An offscreen hosting view has no window background, so the screen gets the real
        // window colour painted behind it; otherwise the transparent pixels would dominate. The
        // colour is a sibling, not a `.background`, so it is painted even if the screen is empty.
        let host = NSHostingView(
            rootView: ZStack {
                Color(nsColor: .windowBackgroundColor)
                view
            }
            .environment(\.colorScheme, dark ? .dark : .light)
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

        for (appearance, screen, isDark) in [("light", light, false), ("dark", dark, true)] {
            let pointSize = screen.rep.size
            let background = try render(Color.clear, size: pointSize, dark: isDark)
            let share = screen.share(drawnOver: background)
            XCTAssertGreaterThan(share, 0, "\(name): empty \(appearance) render", file: file, line: line)
        }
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

        // An empty screen still reports a few points, so ask for more than any empty view has.
        XCTAssertGreaterThan(host.fittingSize.width, 100, "the screen is empty")
        XCTAssertGreaterThan(host.fittingSize.height, 100, "the screen is empty")
        XCTAssertLessThanOrEqual(host.fittingSize.width, minimumWindow.width)
        XCTAssertLessThanOrEqual(host.fittingSize.height, minimumWindow.height)
    }

    // MARK: - Helpers

    private static let metadata = AppMetadata(
        name: "MacGlanz", version: "1.2.3", build: nil,
        copyrightLine: "Copyright © 2026 Ilia Bulychov support@macglanz.com",
        supportURL: AppMetadata.defaultSupportURL
    )

    private static func metadata(supportURL: URL?,
                                 licenseLine: String? = AppMetadata.defaultLicenseLine) -> AppMetadata {
        AppMetadata(
            name: "MacGlanz", version: "1.2.3", build: nil,
            copyrightLine: "Copyright © 2026 Ilia Bulychov support@macglanz.com",
            supportURL: supportURL,
            licenseLine: licenseLine
        )
    }
}
