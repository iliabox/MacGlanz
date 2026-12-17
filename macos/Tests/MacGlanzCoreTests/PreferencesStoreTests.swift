// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import TestingUtilities
import XCTest

/// Settings (docs/04 v0.1): the language picked in MacGlanz and the dry-run switch, stored as
/// app preferences. Tests use an in-memory key-value store, never the real defaults.
final class PreferencesStoreTests: XCTestCase {
    /// `macglanz-cli schedule set` used to change settings the app never reads.
    func testAnotherProgramUsesTheAppsDomain() {
        XCTAssertEqual(DefaultsPreferencesStore.suiteName(ownBundleID: nil), "dev.aistra.macglanz")
        XCTAssertEqual(DefaultsPreferencesStore.suiteName(ownBundleID: "dev.aistra.macglanz.cli"), "dev.aistra.macglanz")
        XCTAssertNil(DefaultsPreferencesStore.suiteName(ownBundleID: "dev.aistra.macglanz"), "the app's own domain is the standard one")
    }

    func testTheLanguageListIsSystemThenTheSevenLanguages() {
        XCTAssertEqual(AppLanguage.allCases.map(\.code), [nil, "en", "uk", "pt-PT", "es", "fr", "de", "it"])
        XCTAssertEqual(
            AppLanguage.allCases.dropFirst().map(\.nativeName),
            ["English", "Українська", "Português (Portugal)", "Español", "Français", "Deutsch", "Italiano"]
        )
    }

    func testDefaultsAreSystemLanguageAndNoDryRun() {
        let store = DefaultsPreferencesStore(values: InMemoryPreferenceValues())
        XCTAssertEqual(store.language, .system)
        XCTAssertFalse(store.dryRun)
    }

    func testChoosingALanguageSetsAppleLanguagesForMacGlanzOnly() {
        let values = InMemoryPreferenceValues()
        let store = DefaultsPreferencesStore(values: values)

        store.setLanguage(.ukrainian)

        XCTAssertEqual(store.language, .ukrainian)
        XCTAssertEqual(values.stringArrayValue(forKey: "AppleLanguages"), ["uk"])
    }

    func testSameAsSystemRemovesTheOverride() {
        let values = InMemoryPreferenceValues()
        let store = DefaultsPreferencesStore(values: values)
        store.setLanguage(.portuguese)

        store.setLanguage(.system)

        XCTAssertEqual(store.language, .system)
        XCTAssertNil(values.stringArrayValue(forKey: "AppleLanguages"))
    }

    func testAnUnknownStoredLanguageReadsAsSystem() {
        let values = InMemoryPreferenceValues()
        values.setValue("xx", forKey: DefaultsPreferencesStore.languageKey)
        XCTAssertEqual(DefaultsPreferencesStore(values: values).language, .system)
    }

    func testDryRunIsRemembered() {
        let values = InMemoryPreferenceValues()
        DefaultsPreferencesStore(values: values).setDryRun(true)
        XCTAssertTrue(DefaultsPreferencesStore(values: values).dryRun)
    }

    func testALanguageIsIdentifiedByItsRawValue() {
        XCTAssertEqual(AppLanguage.allCases.map(\.id), AppLanguage.allCases.map(\.rawValue))
        XCTAssertEqual(AppLanguage.system.id, "system")
    }

    func testTheScheduleDefaultsToOffAndRoundTrips() throws {
        let values = InMemoryPreferenceValues()
        let store = DefaultsPreferencesStore(values: values)

        XCTAssertEqual(store.schedule, ScheduleSettings(), "off, no auto-clean, never run")

        let schedule = ScheduleSettings(frequency: .weekly, autoClean: true, lastRun: Date(timeIntervalSince1970: 1_800_000_000))
        store.setSchedule(schedule)

        XCTAssertEqual(DefaultsPreferencesStore(values: values).schedule, schedule)
    }

    func testACorruptStoredScheduleReadsAsTheDefault() {
        let values = InMemoryPreferenceValues()
        values.setValue(Data("{ not json".utf8), forKey: DefaultsPreferencesStore.scheduleKey)
        XCTAssertEqual(DefaultsPreferencesStore(values: values).schedule, ScheduleSettings())
    }
}
