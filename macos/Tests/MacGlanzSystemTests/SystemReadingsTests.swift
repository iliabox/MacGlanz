// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
@testable import MacGlanzSystem
import XCTest

/// The AppleSmartBattery registry properties are parsed as typed CF values (SPEC-008).
/// Regression tests for the bad-pointer crash in `CFDictionaryGetValue` keys: the parsing
/// runs against plain dictionaries, without the IOKit service.
final class SystemReadingsTests: XCTestCase {
    private func properties(_ values: [String: Any]) -> CFDictionary {
        let dict = NSMutableDictionary()
        for (key, value) in values { dict[key] = value }
        return dict as CFDictionary
    }

    func testParsesAppleSiliconBatteryProperties() {
        let raw = SystemReadings.battery(fromProperties: properties([
            "CurrentCapacity": 80, "MaxCapacity": 100, "DesignCapacity": 5_000,
            "AppleRawMaxCapacity": 4_500, "CycleCount": 312, "IsCharging": true
        ]))

        XCTAssertEqual(raw, RawBattery(currentCapacity: 80, maxCapacity: 100, designCapacity: 5_000,
                                       rawMaxCapacity: 4_500, cycleCount: 312, isCharging: true))
    }

    func testParsesIntelBatteryWithoutRawMaxCapacity() {
        let raw = SystemReadings.battery(fromProperties: properties([
            "CurrentCapacity": 3_000, "MaxCapacity": 4_000, "DesignCapacity": 5_000, "IsCharging": false
        ]))

        XCTAssertEqual(raw, RawBattery(currentCapacity: 3_000, maxCapacity: 4_000, designCapacity: 5_000,
                                       rawMaxCapacity: nil, cycleCount: nil, isCharging: false))
    }

    func testMissingRequiredKeysGiveNoReading() {
        XCTAssertNil(SystemReadings.battery(fromProperties: properties(["MaxCapacity": 100])))
        XCTAssertNil(SystemReadings.battery(fromProperties: properties(["CurrentCapacity": 80])))
        XCTAssertNil(SystemReadings.battery(fromProperties: properties([:])))
    }

    func testWronglyTypedValuesAreIgnored() {
        XCTAssertNil(SystemReadings.battery(fromProperties: properties([
            "CurrentCapacity": "80" as NSString, "MaxCapacity": 100
        ])), "a string capacity is not a CFNumber")

        let fallback = SystemReadings.battery(fromProperties: properties([
            "CurrentCapacity": 80, "MaxCapacity": 100, "IsCharging": "yes" as NSString
        ]))
        XCTAssertEqual(fallback?.isCharging, false, "a non-boolean IsCharging defaults to false")
    }

    private func smartProperties(_ smartInfo: [String: Any]?) -> CFDictionary {
        var values: [String: Any] = ["Device Characteristics": ["Vendor": "Apple"]]
        if let smartInfo { values["SMART Information"] = smartInfo }
        return properties(values)
    }

    func testParsesTheSmartOverallHealth() {
        let smart = SystemReadings.smart(fromProperties: smartProperties(["Overall Health": "Verified" as NSString]))
        XCTAssertEqual(smart, DiskSmartStatus(health: "Verified"))

        let failing = SystemReadings.smart(fromProperties: smartProperties(["Overall Health": "Failing!" as NSString]))
        XCTAssertEqual(failing, DiskSmartStatus(health: "Failing!"))
    }

    func testNoSmartBlockOrNoHealthGivesNoReading() {
        XCTAssertNil(SystemReadings.smart(fromProperties: smartProperties(nil)), "no SMART Information at all")
        XCTAssertNil(SystemReadings.smart(fromProperties: smartProperties(["Overall Health": 0])),
                     "a non-string health is not a verdict")
        XCTAssertNil(SystemReadings.smart(fromProperties: smartProperties(["Other": "x" as NSString])),
                     "no Overall Health key")
        XCTAssertNil(SystemReadings.smart(fromProperties: properties(["SMART Information": "yes" as NSString])),
                     "SMART Information must be a dictionary")
    }
}
