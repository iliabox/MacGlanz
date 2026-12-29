// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import XCTest

/// REQ-UI-12 for the menu bar agent: it is a program of its own, so it carries its own catalog and
/// language list, and takes the language from MacGlanz's settings.
final class AgentLocalizationTests: XCTestCase {
    private var root: URL {
        var url = URL(filePath: #filePath)
        for _ in 0..<4 { url.deleteLastPathComponent() }
        return url
    }

    private func text(_ path: String) throws -> String {
        try String(contentsOf: root.appending(path: path), encoding: .utf8)
    }

    private func languages(of plist: String) throws -> [String] {
        let data = try Data(contentsOf: root.appending(path: plist))
        let values = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        return values?["CFBundleLocalizations"] as? [String] ?? []
    }

    func testBothAgentPackagesDeclareTheAppsLanguages() throws {
        XCTAssertEqual(try languages(of: "xcode/Agent-Info.plist"), AppLanguage.allCases.compactMap(\.code))
        XCTAssertTrue(try text("scripts/package-agent.sh").contains("add-localizations.sh"))
    }

    func testEveryStringTheAgentShowsIsInItsCatalog() throws {
        let source = try text("macos/Sources/MacGlanzAgent/MacGlanzAgent.swift")
        let catalog = try text("macos/Sources/MacGlanzAgent/Resources/Localizable.xcstrings")
        let strings = try XCTUnwrap(
            (JSONSerialization.jsonObject(with: Data(catalog.utf8)) as? [String: Any])?["strings"] as? [String: Any]
        )
        // A string literal given to `loc`, with its interpolations (one level of parentheses inside).
        let interpolation = /\\\((?:[^()]|\([^()]*\))*\)/
        let shown = source.matches(of: /loc\("((?:\\\((?:[^()]|\([^()]*\))*\)|[^"\\])*)"\)/).map {
            String($0.1).replacing(interpolation, with: "%@")
        }
        XCTAssertEqual(Set(shown), Set(strings.keys))
        // No text on screen may bypass the catalog.
        XCTAssertNil(source.firstMatch(of: /\b(Text|Button|Label|ProgressView)\("/))
        XCTAssertNil(source.firstMatch(of: /row\("/))
    }

    /// Without an `en.lproj` the English choice would fall through to the system's language.
    func testTheCatalogHasEveryLanguageEnglishIncluded() throws {
        let catalog = try text("macos/Sources/MacGlanzAgent/Resources/Localizable.xcstrings")
        let strings = try XCTUnwrap(
            (JSONSerialization.jsonObject(with: Data(catalog.utf8)) as? [String: Any])?["strings"]
                as? [String: [String: Any]]
        )
        for (key, entry) in strings {
            let translations = try XCTUnwrap(entry["localizations"] as? [String: Any], key)
            XCTAssertEqual(Set(translations.keys), Set(AppLanguage.allCases.compactMap(\.code)), key)
        }
    }

    func testTheAgentSpeaksTheLanguageMacOSWouldPickForTheApp() {
        XCTAssertEqual(AppLanguage.resolved(from: ["uk"]), .ukrainian)
        XCTAssertEqual(AppLanguage.resolved(from: ["de-AT", "fr-FR"]), .german)
        XCTAssertEqual(AppLanguage.resolved(from: ["ja-JP", "it-IT"]), .italian)
        XCTAssertEqual(AppLanguage.resolved(from: ["pt-PT"]), .portuguese)
        XCTAssertEqual(AppLanguage.resolved(from: ["ja-JP"]), .english)
        XCTAssertEqual(AppLanguage.resolved(from: []), .english)
    }

    /// The choice in Settings is `AppleLanguages` in MacGlanz's domain; without one, the system's list applies.
    func testTheAgentReadsTheLanguagesOfTheAppsDomain() {
        let domain = "dev.aistra.macglanz.tests.\(UUID().uuidString)"
        let key = "AppleLanguages" as CFString
        defer {
            CFPreferencesSetAppValue(key, nil, domain as CFString)
            CFPreferencesAppSynchronize(domain as CFString)
        }
        let system = AppLanguage.preferredLanguages(ofDomain: domain)
        XCTAssertFalse(system.isEmpty)

        CFPreferencesSetAppValue(key, ["es"] as CFArray, domain as CFString)
        XCTAssertEqual(AppLanguage.preferredLanguages(ofDomain: domain), ["es"])

        CFPreferencesSetAppValue(key, nil, domain as CFString)
        XCTAssertEqual(AppLanguage.preferredLanguages(ofDomain: domain), system)
    }

    /// SPEC-020: a language an administrator pinned wins, as it does in the app.
    func testAPinnedLanguageWinsOverTheChoiceInTheApp() {
        let domain = "dev.aistra.macglanz.tests.\(UUID().uuidString)"
        let key = "AppleLanguages" as CFString
        CFPreferencesSetAppValue(key, ["es"] as CFArray, domain as CFString)
        defer {
            CFPreferencesSetAppValue(key, nil, domain as CFString)
            CFPreferencesAppSynchronize(domain as CFString)
        }
        XCTAssertEqual(AppLanguage.ofApp(pinned: nil, domain: domain), .spanish)
        XCTAssertEqual(AppLanguage.ofApp(pinned: .german, domain: domain), .german)
        // Pinned to the system: the choice in the app does not count.
        let system = UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)?["AppleLanguages"]
        XCTAssertEqual(AppLanguage.ofApp(pinned: .system, domain: domain), .resolved(from: system as? [String] ?? []))
    }
}
