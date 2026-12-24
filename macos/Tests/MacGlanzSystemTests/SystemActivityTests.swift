// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import MacGlanzSystem
import TestingUtilities
import XCTest

/// Read only: asks what runs, starts and stops nothing.
final class SystemActivityTests: XCTestCase {
    private struct Processes: ProcessSampling {
        let names: [String]
        func sample() -> [ProcessSample] {
            names.enumerated().map { ProcessSample(pid: Int32($0.offset + 1), name: $0.element, cpuTime: 0, memory: 0) }
        }
    }

    func testAProcessIsFoundByItsName() {
        let activity = SystemActivity(apps: SpyRunningApps(), processes: Processes(names: ["launchd", "xcodebuild"]))

        XCTAssertEqual(activity.isProcessRunning(name: "xcodebuild"), true)
        XCTAssertEqual(activity.isProcessRunning(name: "swift-build"), false)
    }

    func testAnUnreadableProcessListIsUnknown() {
        let activity = SystemActivity(apps: SpyRunningApps(), processes: Processes(names: []))

        XCTAssertNil(activity.isProcessRunning(name: "xcodebuild"))
    }

    func testThisMacAnswers() {
        let activity = SystemActivity()

        XCTAssertEqual(activity.isProcessRunning(name: "no-such-process-\(UUID().uuidString)"), false)
        XCTAssertEqual(activity.isAppRunning(bundleID: "dev.aistra.macglanz.tests.none"), false)
    }
}
