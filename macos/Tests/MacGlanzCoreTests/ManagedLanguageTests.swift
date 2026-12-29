// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import TestingUtilities
import XCTest

/// SPEC-020 REQ-MDM-02: the app comes up in the pinned language, and the person's own choice is never
/// written over, so it is back once the pin is gone.
final class ManagedLanguageTests: XCTestCase {
    private let key = "AppleLanguages"
    private var arguments: [String: Any] = [:]

    override func setUp() {
        arguments = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
    }

    override func tearDown() {
        UserDefaults.standard.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
    }

    private var launchLanguages: [String]? {
        UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)[key] as? [String]
    }

    private func store(pinning language: AppLanguage?) -> ManagedPreferencesStore {
        let chosen = InMemoryPreferencesStore(language: .french, dryRun: false)
        return ManagedPreferencesStore(base: chosen, managed: ManagedConfig(language: language))
    }

    func testAPinnedLanguageIsTheLanguageOfThisLaunch() {
        store(pinning: .german).applyManagedLanguage()

        XCTAssertEqual(launchLanguages, ["de"])
        XCTAssertEqual(UserDefaults.standard.stringArray(forKey: key), ["de"])
    }

    func testAPinToTheSystemLanguageWinsOverThePersonsChoice() {
        let system = UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)?[key] as? [String]

        store(pinning: .system).applyManagedLanguage()

        XCTAssertEqual(launchLanguages, system)
    }

    func testWithoutAPinTheLaunchIsLeftAlone() {
        let before = launchLanguages

        store(pinning: nil).applyManagedLanguage()

        XCTAssertEqual(launchLanguages, before)
    }

    func testAWrittenDefaultLanguageAppliesOnlyWhileThePersonHasNotChosen() {
        let values = InMemoryPreferenceValues()
        let store = DefaultsPreferencesStore(values: values, defaults: PreferenceDefaults(language: .german))

        store.applyDefaultLanguage()
        XCTAssertEqual(launchLanguages, ["de"])

        UserDefaults.standard.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
        let before = launchLanguages
        store.setLanguage(.french)
        store.applyDefaultLanguage()
        XCTAssertEqual(launchLanguages, before)
    }

    /// macOS decides which strings to load, so this starts a real app bundle built from the
    /// preference code. It has a bundle id of its own, so no real settings are touched.
    func testAnAppComesUpInThePinnedLanguageAndThenInTheChosenOneAgain() throws {
        let probe = try makeProbe()
        defer { probe.remove() }

        XCTAssertEqual(try probe.run("choose-french"), "Langue")
        XCTAssertEqual(try probe.run("pinned-german"), "Sprache")
        XCTAssertEqual(try probe.run("unpinned"), "Langue")
    }

    private struct Probe {
        let folder: URL
        let executable: URL

        func run(_ mode: String) throws -> String {
            try ManagedLanguageTests.run(executable, [mode])
        }

        func remove() {
            _ = try? run("forget")
            try? FileManager.default.removeItem(at: folder)
        }
    }

    private func makeProbe() throws -> Probe {
        var root = URL(filePath: #filePath)
        for _ in 0..<3 { root.deleteLastPathComponent() }
        let manager = FileManager.default
        let folder = manager.temporaryDirectory.appending(component: "ManagedLanguageTests-\(UUID().uuidString)")
        let contents = folder.appending(path: "Probe.app/Contents")
        let executable = contents.appending(path: "MacOS/Probe")
        // Always the same id: macOS leaves an empty preferences file for every domain ever used.
        let bundleID = "dev.aistra.macglanz.languageprobe"
        try manager.createDirectory(at: executable.deletingLastPathComponent(), withIntermediateDirectories: true)

        let words = ["en": "Language", "fr": "Langue", "de": "Sprache"]
        for (code, word) in words {
            let lproj = contents.appending(path: "Resources/\(code).lproj")
            try manager.createDirectory(at: lproj, withIntermediateDirectories: true)
            try "\"Language\" = \"\(word)\";".write(
                to: lproj.appending(component: "Localizable.strings"), atomically: true, encoding: .utf8
            )
        }
        let plist: [String: Any] = [
            "CFBundleExecutable": "Probe", "CFBundlePackageType": "APPL", "CFBundleIdentifier": bundleID,
            "CFBundleDevelopmentRegion": "en", "CFBundleLocalizations": Array(words.keys)
        ]
        try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            .write(to: contents.appending(component: "Info.plist"))

        let source = folder.appending(component: "main.swift")
        try """
        import Foundation
        switch CommandLine.arguments[1] {
        case "choose-french": DefaultsPreferencesStore().setLanguage(.french)
        case "pinned-german": ProcessLanguage.use(.german)
        case "forget": UserDefaults.standard.removePersistentDomain(forName: "\(bundleID)")
        default: break
        }
        print(String(localized: "Language"))
        """.write(to: source, atomically: true, encoding: .utf8)
        let preferences = root.appending(path: "Sources/MacGlanzCore/Settings/Preferences.swift")
        try Self.run(URL(filePath: "/usr/bin/xcrun"), ["swiftc", preferences.path, source.path, "-o", executable.path])
        return Probe(folder: folder, executable: executable)
    }

    @discardableResult
    private static func run(_ executable: URL, _ arguments: [String]) throws -> String {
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
