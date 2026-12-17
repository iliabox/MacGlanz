// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import TestingUtilities
import XCTest

/// SPEC-013 REQ-AUT-02: the launchd plist is generated as pure XML, and the manager installs,
/// removes and reports jobs through a mock store and a fake controller — no real launchd.
final class LaunchdJobTests: XCTestCase {
    private let agents = URL(filePath: "/Users/test/Library/LaunchAgents", directoryHint: .isDirectory)

    private func job() -> LaunchdJob {
        LaunchdJob(label: "dev.aistra.macglanz.scan", programArguments: ["/usr/local/bin/macglanz-cli", "scan"], startInterval: 86_400)
    }

    func testThePlistHasTheLabelProgramAndInterval() throws {
        let xml = job().plistXML()

        XCTAssertTrue(xml.contains("<key>Label</key><string>dev.aistra.macglanz.scan</string>"))
        XCTAssertTrue(xml.contains("<string>/usr/local/bin/macglanz-cli</string>"))
        XCTAssertTrue(xml.contains("<string>scan</string>"))
        XCTAssertTrue(xml.contains("<key>StartInterval</key><integer>86400</integer>"))
        XCTAssertTrue(xml.hasPrefix("<?xml version=\"1.0\" encoding=\"UTF-8\"?>"))
        XCTAssertTrue(xml.contains("<plist version=\"1.0\">"))
    }

    func testPlistStringsAreEscaped() {
        let job = LaunchdJob(label: "a<b>&c", programArguments: ["/bin/echo", "x<y"], startInterval: 60)
        let xml = job.plistXML()

        XCTAssertTrue(xml.contains("a&lt;b&gt;&amp;c"))
        XCTAssertTrue(xml.contains("x&lt;y"))
        XCTAssertFalse(xml.contains("a<b>"))
    }

    func testInstallWritesThePlistAndLoadsIt() throws {
        let store = MockFileStore()
        let controller = StubLaunchdController()
        let manager = LaunchdJobManager(store: store, controller: controller, agentsDirectory: agents)

        try manager.install(job())

        let plist = agents.appending(component: "dev.aistra.macglanz.scan.plist", directoryHint: .notDirectory)
        XCTAssertTrue(store.exists(plist))
        let written = String(bytes: try store.data(contentsOf: plist), encoding: .utf8) ?? ""
        XCTAssertTrue(written.contains("<key>StartInterval</key><integer>86400</integer>"))
        XCTAssertEqual(controller.loads, ["dev.aistra.macglanz.scan"])
        XCTAssertEqual(manager.status(label: "dev.aistra.macglanz.scan"), LaunchdJobStatus(installed: true, loaded: true))
    }

    /// launchd keeps the old interval of a loaded job, so a new one needs an unload first.
    func testInstallingAgainReplacesTheLoadedJob() throws {
        let controller = StubLaunchdController()
        let manager = LaunchdJobManager(store: MockFileStore(), controller: controller, agentsDirectory: agents)

        try manager.install(job())
        try manager.install(job())

        XCTAssertEqual(controller.unloads, ["dev.aistra.macglanz.scan"])
        XCTAssertEqual(controller.loads.count, 2)
        XCTAssertTrue(manager.status(label: "dev.aistra.macglanz.scan").loaded)
    }

    func testAJobLaunchdDidNotTakeLeavesNoPlist() {
        let manager = LaunchdJobManager(
            store: MockFileStore(), controller: StubLaunchdController(ignoresLoads: true), agentsDirectory: agents
        )

        XCTAssertThrowsError(try manager.install(job())) {
            XCTAssertEqual($0 as? LaunchdJobError, .notLoaded(label: "dev.aistra.macglanz.scan"))
            XCTAssertTrue($0.localizedDescription.contains("did not load"))
        }
        XCTAssertFalse(manager.status(label: "dev.aistra.macglanz.scan").installed)
    }

    func testRemoveUnloadsAndDeletesThePlist() throws {
        let store = MockFileStore()
        let controller = StubLaunchdController()
        let manager = LaunchdJobManager(store: store, controller: controller, agentsDirectory: agents)
        try manager.install(job())

        try manager.remove(label: "dev.aistra.macglanz.scan")

        XCTAssertEqual(controller.unloads, ["dev.aistra.macglanz.scan"])
        XCTAssertFalse(store.exists(agents.appending(component: "dev.aistra.macglanz.scan.plist", directoryHint: .notDirectory)))
        XCTAssertEqual(manager.status(label: "dev.aistra.macglanz.scan"), LaunchdJobStatus(installed: false, loaded: false))
    }

    func testDefaultAgentsDirectoryIsUnderLibraryLaunchAgents() {
        let dir = LaunchdJobManager.defaultAgentsDirectory(home: URL(filePath: "/Users/test", directoryHint: .isDirectory))
        XCTAssertEqual(dir.lastPathComponent, "LaunchAgents")
        XCTAssertTrue(dir.path(percentEncoded: false).hasPrefix("/Users/test/Library/"))
    }
}
