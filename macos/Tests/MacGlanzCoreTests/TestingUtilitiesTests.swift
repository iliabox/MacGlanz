// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import TestingUtilities
import XCTest

/// The test doubles themselves: their error paths and accessors, exercised directly so the
/// shared fakes stay fully covered too. Every test builds fresh instances.
final class TestingUtilitiesTests: XCTestCase {
    // MARK: MockFileStore error paths

    func testMockStoreWriteAndAppendFailWhenWritesAreDisabled() {
        let store = MockFileStore()
        store.failWrites = true
        let url = URL(filePath: "/a/b.txt")
        XCTAssertThrowsError(try store.write(Data("x".utf8), to: url))
        XCTAssertThrowsError(try store.append(Data("x".utf8), to: url))
        XCTAssertThrowsError(try store.createFileIfMissing(at: url))
        XCTAssertTrue(store.written.isEmpty)
        XCTAssertTrue(store.appended.isEmpty)
    }

    func testMockStoreRefusesToTreatAFileAsADirectory() throws {
        let store = MockFileStore()
        store.addFile("/a/file.txt", size: 1)
        XCTAssertThrowsError(try store.contentsOfDirectory(at: URL(filePath: "/a/file.txt")))
        XCTAssertThrowsError(try store.data(contentsOf: URL(filePath: "/a/file.txt")), "a size-only node has no data")
        XCTAssertThrowsError(try store.write(Data("x".utf8), to: URL(filePath: "/a/file.txt/child")))
        XCTAssertThrowsError(try store.moveItem(at: URL(filePath: "/a/missing"), to: URL(filePath: "/a/other")))
        XCTAssertThrowsError(try store.trashItem(at: URL(filePath: "/a/missing")))
        XCTAssertThrowsError(try store.overwriteWithRandomData(at: URL(filePath: "/a"), size: 0, passes: 1))
        XCTAssertThrowsError(try store.attributes(of: URL(filePath: "/a/missing")))
    }

    func testMockStoreRecordsAppendsMovesAndTrashes() throws {
        let store = MockFileStore()
        let url = URL(filePath: "/a/log.txt")
        try store.append(Data("one".utf8), to: url)
        try store.append(Data("two".utf8), to: url)
        XCTAssertEqual(try store.data(contentsOf: url), Data("onetwo".utf8))
        XCTAssertEqual(store.appended.count, 2)

        store.addFile("/a/x", size: 5)
        try store.moveItem(at: URL(filePath: "/a/x"), to: URL(filePath: "/a/y"))
        XCTAssertEqual(store.moved.map(\.to), [URL(filePath: "/a/y")])
        XCTAssertTrue(store.exists(URL(filePath: "/a/y")))
        XCTAssertFalse(store.exists(URL(filePath: "/a/x")))

        let trashed = try store.trashItem(at: URL(filePath: "/a/y"))
        XCTAssertEqual(trashed, URL(filePath: "/.Trash/y"))
        XCTAssertEqual(store.trashed, [URL(filePath: "/a/y")])

        store.addFileData("/a/z", Data("z".utf8))
        try store.overwriteWithRandomData(at: URL(filePath: "/a/z"), size: 1, passes: 3)
        XCTAssertEqual(store.overwritten, [MockFileStore.OverwriteCall(url: URL(filePath: "/a/z"), size: 1, passes: 3)])
    }

    // MARK: MockClock, InMemoryReportStore, InMemorySnapshotStore

    func testMockClockSetReplacesTheTime() {
        let clock = MockClock()
        let later = Date(timeIntervalSince1970: 2_000_000_000)
        clock.set(later)
        XCTAssertEqual(clock.now(), later)
        clock.advance(by: 10)
        XCTAssertEqual(clock.now(), later.addingTimeInterval(10))
    }

    func testInMemoryReportStoreRoundTripsAndListsNewestFirst() throws {
        let store = InMemoryReportStore()
        let old = ScanReport(module: "m", items: [], startedAt: Date(timeIntervalSince1970: 1_000),
                             finishedAt: Date(timeIntervalSince1970: 1_010))
        let new = ScanReport(module: "m", items: [], startedAt: Date(timeIntervalSince1970: 2_000),
                             finishedAt: Date(timeIntervalSince1970: 2_010))
        let oldID = try store.save(old)
        _ = try store.save(new)

        XCTAssertEqual(try store.report(id: oldID), old)
        XCTAssertNil(try store.report(id: UUID()))
        XCTAssertEqual(try store.reports().map(\.finishedAt), [new.finishedAt, old.finishedAt])
        XCTAssertEqual(store.stored.count, 2)
    }

    func testInMemorySnapshotStoreSavesReadsPrunesAndCanFail() throws {
        let store = InMemorySnapshotStore()
        let snapshot = DiskSnapshot(takenAt: Date(timeIntervalSince1970: 1_000), entries: [])
        try store.save(snapshot)

        XCTAssertEqual(try store.snapshots(), [snapshot])
        XCTAssertEqual(store.saved, [snapshot])

        try store.prune(keeping: RetentionPolicy(daily: 0, weekly: 0))
        XCTAssertTrue(try store.snapshots().isEmpty)

        store.failSave = true
        XCTAssertThrowsError(try store.save(snapshot))
        store.failRead = true
        XCTAssertThrowsError(try store.snapshots())
    }

    func testStubSnapshotCapturerReturnsTheFixedSnapshotAndRecordsCalls() async {
        let snapshot = DiskSnapshot(takenAt: Date(timeIntervalSince1970: 1_000), entries: [])
        let capturer = StubSnapshotCapturer(snapshot)
        let root = URL(filePath: "/Users/test", directoryHint: .isDirectory)
        let takenAt = Date(timeIntervalSince1970: 2_000)

        let result = await capturer.capture(root: root, takenAt: takenAt)

        XCTAssertEqual(result, snapshot)
        XCTAssertEqual(capturer.calls.count, 1)
        XCTAssertEqual(capturer.calls.first?.root, root)
        XCTAssertEqual(capturer.calls.first?.takenAt, takenAt)
    }

    // MARK: More mock paths

    func testMockStoreCreateFileIfMissing() throws {
        let store = MockFileStore()
        store.addDirectory("/a")
        let url = URL(filePath: "/a/new.txt")
        try store.createFileIfMissing(at: url)
        XCTAssertTrue(store.exists(url))
        try store.createFileIfMissing(at: url) // already there: no-op
        XCTAssertEqual(try store.data(contentsOf: url), Data())

        store.addFile("/a/blocker", size: 1)
        XCTAssertThrowsError(try store.createFileIfMissing(at: URL(filePath: "/a/blocker/child.txt")))
    }

    func testMockStoreAppendRefusesNonFileTargets() throws {
        let store = MockFileStore()
        store.addDirectory("/a/dir")
        store.addFile("/a/blocker", size: 1)

        XCTAssertThrowsError(try store.append(Data("x".utf8), to: URL(filePath: "/a/dir")))
        XCTAssertThrowsError(try store.append(Data("x".utf8), to: URL(filePath: "/a/blocker/child")))
    }

    func testStubApprovalBridgeRecordsPublishedRequestsAndDecisions() throws {
        let bridge = StubApprovalBridge()
        let request = PendingAgentRequest(
            code: "GLZ-AAAA", action: .clean, summary: "s", itemCount: 1, totalBytes: 10,
            requestedAt: Date(timeIntervalSince1970: 1_000)
        )
        try bridge.publish(request)
        try bridge.publish(nil)

        XCTAssertEqual(bridge.published.count, 2)
        XCTAssertNil(try bridge.pending())
        try bridge.publish(request)
        try bridge.decide(AgentDecision(code: "GLZ-AAAA", approved: true, decidedAt: Date(timeIntervalSince1970: 2_000)))
        XCTAssertEqual(bridge.decision(for: "GLZ-AAAA")?.approved, true)
        XCTAssertEqual(try bridge.pending(), request, "an approved request waits for its code")
        try bridge.decide(AgentDecision(code: "GLZ-AAAA", approved: false, decidedAt: Date(timeIntervalSince1970: 2_000)))
        XCTAssertNil(try bridge.pending(), "a cancelled request is cleared")
    }

    func testStubAgentPolicyStoreAndStubAppIndexAccessors() throws {
        let policies = StubAgentPolicyStore()
        let policy = AgentPolicy(label: "p", capBytes: 5)
        try policies.add(policy)
        XCTAssertEqual(try policies.policies(), [policy])
        XCTAssertEqual(try policies.activePolicy(id: policy.id), policy)
        try policies.revoke(id: policy.id, at: Date(timeIntervalSince1970: 3_000))
        XCTAssertNil(try policies.activePolicy(id: policy.id))

        let apps = StubAppIndex([AppInfo(bundleID: "b", name: "n", path: URL(filePath: "/a"))])
        XCTAssertEqual(apps.allApps().count, 1)
        XCTAssertEqual(apps.calls, 1)
    }

    func testInMemorySnapshotStoreFailureFlagsReadBack() throws {
        let store = InMemorySnapshotStore()
        store.failRead = true
        store.failSave = true
        XCTAssertTrue(store.failRead)
        XCTAssertTrue(store.failSave)
        XCTAssertThrowsError(try store.snapshots())
        XCTAssertThrowsError(try store.save(DiskSnapshot(takenAt: Date(timeIntervalSince1970: 1), entries: [])))
    }
}
