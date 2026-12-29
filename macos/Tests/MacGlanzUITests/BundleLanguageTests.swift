// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
@testable import MacGlanzUI
import XCTest

/// macOS picks an app's language from what the app bundle's own Info.plist declares, not from the
/// String Catalog inside it. So these tests start a real app bundle and ask it for a UI string.
final class BundleLanguageTests: XCTestCase {
    private var root: URL {
        var url = URL(filePath: #filePath)
        for _ in 0..<4 { url.deleteLastPathComponent() }
        return url
    }

    /// The direct download and the App Store package made by the scripts.
    func testAScriptPackagedAppSpeaksTheChosenLanguage() throws {
        try assertSpeaksEveryLanguage { plist in
            try run(URL(filePath: "/bin/bash"), [root.appending(path: "scripts/add-localizations.sh").path, plist.path])
        }
    }

    func testTheXcodeBuiltAppSpeaksTheChosenLanguage() throws {
        try assertSpeaksEveryLanguage { plist in
            try FileManager.default.removeItem(at: plist)
            try FileManager.default.copyItem(at: root.appending(path: "xcode/App-Info.plist"), to: plist)
        }
    }

    func testEveryPackagingScriptAddsTheLanguages() throws {
        for path in ["scripts/package-app.sh", ".github/workflows/release.yml"] {
            let script = try String(contentsOf: root.appending(path: path), encoding: .utf8)
            XCTAssertTrue(script.contains("add-localizations.sh"), path)
        }
    }

    private func assertSpeaksEveryLanguage(writePlist: (URL) throws -> Void) throws {
        let manager = FileManager.default
        let folder = manager.temporaryDirectory.appending(component: "BundleLanguageTests-\(UUID().uuidString)")
        defer { try? manager.removeItem(at: folder) }
        let contents = folder.appending(path: "Probe.app/Contents")
        let executable = contents.appending(path: "MacOS/Probe")
        let resources = contents.appending(component: "Resources")
        let catalog = resources.appending(component: Bundle.module.bundleURL.lastPathComponent)
        try manager.createDirectory(at: executable.deletingLastPathComponent(), withIntermediateDirectories: true)
        try manager.createDirectory(at: resources, withIntermediateDirectories: true)
        try manager.copyItem(at: Bundle.module.bundleURL, to: catalog)

        let source = folder.appending(component: "main.swift")
        try """
        import Foundation
        let catalog = Bundle.main.resourceURL!.appending(component: "\(catalog.lastPathComponent)")
        print(String(localized: "Language", bundle: Bundle(url: catalog)!))
        """.write(to: source, atomically: true, encoding: .utf8)
        try run(URL(filePath: "/usr/bin/xcrun"), ["swiftc", source.path, "-o", executable.path])

        let plist = contents.appending(component: "Info.plist")
        let base: [String: Any] = ["CFBundleExecutable": "Probe", "CFBundlePackageType": "APPL"]
        try PropertyListSerialization.data(fromPropertyList: base, format: .xml, options: 0).write(to: plist)
        try writePlist(plist)

        for language in AppLanguage.allCases {
            guard let code = language.code else { continue }
            let strings = try XCTUnwrap(Bundle.module.url(
                forResource: "Localizable", withExtension: "strings", subdirectory: nil, localization: code
            ), code)
            let table = try XCTUnwrap(NSDictionary(contentsOf: strings) as? [String: String], code)
            // The same list macOS reads, whether it comes from Settings or from the system's languages.
            let shown = try run(executable, ["-AppleLanguages", "(\"\(code)\")"])
            // English is the source language: its table has no entry for a plain key.
            XCTAssertEqual(shown, table["Language"] ?? "Language", code)
        }
    }

    @discardableResult
    private func run(_ executable: URL, _ arguments: [String]) throws -> String {
        let process = Process()
        let output = Pipe()
        process.executableURL = executable
        process.arguments = arguments
        process.standardOutput = output
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0, "\(executable.lastPathComponent) \(arguments)")
        return String(bytes: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }
}
