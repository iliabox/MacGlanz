// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import TestingUtilities
import XCTest

/// SPEC-013 with owner decisions 1A–3A: Off, Daily or Weekly; a run is due once its interval has
/// passed since the last one, so a missed run happens once. Off and no auto-clean by default.
final class ScheduleTests: XCTestCase {
    private static let now = Date(timeIntervalSince1970: 2_000_000_000)
    private static let hour: TimeInterval = 3_600

    func testDueOnceTheIntervalHasPassed() {
        XCTAssertFalse(ScheduleFrequency.off.isDue(lastRun: nil, now: Self.now))
        XCTAssertTrue(ScheduleFrequency.daily.isDue(lastRun: Self.now - 25 * Self.hour, now: Self.now))
        XCTAssertFalse(ScheduleFrequency.daily.isDue(lastRun: Self.now - 23 * Self.hour, now: Self.now))
        XCTAssertFalse(ScheduleFrequency.weekly.isDue(lastRun: Self.now - 6 * 24 * Self.hour, now: Self.now))
        XCTAssertTrue(ScheduleFrequency.weekly.isDue(lastRun: Self.now - 30 * 24 * Self.hour, now: Self.now), "missed runs: once")
        XCTAssertTrue(ScheduleFrequency.daily.isDue(lastRun: nil, now: Self.now))
    }

    func testOffWithoutAutoCleanByDefaultAndRemembered() {
        let values = InMemoryPreferenceValues()
        XCTAssertEqual(DefaultsPreferencesStore(values: values).schedule, ScheduleSettings())
        XCTAssertEqual(ScheduleSettings().frequency, .off)
        XCTAssertFalse(ScheduleSettings().autoClean)

        let chosen = ScheduleSettings(frequency: .weekly, autoClean: true, lastRun: Self.now)
        DefaultsPreferencesStore(values: values).setSchedule(chosen)

        XCTAssertEqual(DefaultsPreferencesStore(values: values).schedule, chosen)
    }
}
