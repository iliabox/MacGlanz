// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import MacGlanzMCP
import TestingUtilities
import XCTest

/// SPEC-016 §5: confirmation tokens are single-use, bound to the exact plan hash, expire with the
/// clock, and a few wrong codes drop the request. Mock clock only, never a real one.
final class ConfirmationServiceTests: XCTestCase {
    private static let time = Date(timeIntervalSince1970: 1_800_000_000)

    private func item(_ path: String, _ size: Int64) -> ScanItem {
        ScanItem(path: URL(filePath: path), size: size, category: .systemJunk, discoveredAt: Self.time)
    }

    func testTheHumanCodeIsFourUnambiguousCharacters() {
        let service = ConfirmationService(clock: MockClock(Self.time))
        let issued = service.issue(kind: .clean, actionHash: "h")

        let code = service.pending(for: issued.token)?.code ?? ""
        XCTAssertTrue(code.hasPrefix("GLZ-"))
        XCTAssertEqual(code.count, 8)
        let alphabet = Set("ABCDEFGHJKMNPQRSTUVWXYZ23456789")
        XCTAssertTrue(Set(code.dropFirst(4)).isSubset(of: alphabet), "no 0/O/1/I/L to misread off a screen")
    }

    func testATokenVerifiesOnceForItsExactPlanHashAndCode() {
        let service = ConfirmationService(clock: MockClock(Self.time))
        let issued = service.issue(kind: .clean, actionHash: "plan-hash", items: [item("/a", 10)])
        let pending = service.pending(for: issued.token)
        let code = pending?.code ?? ""

        XCTAssertEqual(service.check(humanCode: code, token: issued.token, actionHash: "plan-hash"), .accepted)
        XCTAssertEqual(service.check(humanCode: code, token: issued.token, actionHash: "plan-hash"), .unknown,
                       "single-use: the second call fails")
        XCTAssertFalse(service.consume(token: issued.token, actionHash: "plan-hash"))
    }

    func testAWrongHashOrCodeFailsAndKeepsTheRequest() {
        let service = ConfirmationService(clock: MockClock(Self.time))
        let issued = service.issue(kind: .clean, actionHash: "right", items: [])
        let code = service.pending(for: issued.token)?.code ?? ""

        XCTAssertEqual(service.check(humanCode: code, token: issued.token, actionHash: "wrong"), .unknown)
        XCTAssertFalse(service.consume(token: issued.token, actionHash: "wrong"))
        XCTAssertEqual(service.check(humanCode: "wrong", token: issued.token, actionHash: "right"), .wrongCode(attemptsLeft: 4))
        XCTAssertNotNil(service.pending(for: issued.token), "one typing mistake does not cost the request")
    }

    func testTooManyWrongCodesDropOnlyThatRequest() {
        let service = ConfirmationService(clock: MockClock(Self.time))
        let guessed = service.issue(kind: .clean, actionHash: "one")
        let other = service.issue(kind: .clean, actionHash: "two")
        let code = service.pending(for: guessed.token)?.code ?? ""

        let answers = (0..<ConfirmationService.maxCodeAttempts).map { _ in
            service.check(humanCode: "wrong", token: guessed.token, actionHash: "one")
        }

        XCTAssertEqual(answers, [4, 3, 2, 1].map { .wrongCode(attemptsLeft: $0) } + [.lockedOut])
        XCTAssertEqual(service.check(humanCode: code, token: guessed.token, actionHash: "one"), .unknown, "the right code is too late")
        XCTAssertEqual(service.check(humanCode: "wrong", token: other.token, actionHash: "two"), .wrongCode(attemptsLeft: 4))
    }

    func testACodeTypedInLowercaseOrWithSpacesCounts() {
        let service = ConfirmationService(clock: MockClock(Self.time))
        let issued = service.issue(kind: .clean, actionHash: "h")
        let code = service.pending(for: issued.token)?.code ?? ""

        XCTAssertEqual(service.check(humanCode: " \(code.lowercased())\n", token: issued.token, actionHash: "h"), .accepted)
    }

    func testTokensAndPendingsExpireWithTheClock() {
        let clock = MockClock(Self.time)
        let service = ConfirmationService(clock: clock)
        let issued = service.issue(kind: .undo, actionHash: "undo:1", operationID: UUID())
        let code = service.pending(for: issued.token)?.code ?? ""
        XCTAssertNotNil(service.pending(for: issued.token))

        clock.advance(by: 601) // past the 10-minute TTL

        XCTAssertNil(service.pending(for: issued.token))
        XCTAssertEqual(service.check(humanCode: code, token: issued.token, actionHash: "undo:1"), .unknown)
        XCTAssertFalse(service.consume(token: issued.token, actionHash: "undo:1"))
    }

    func testCancelDropsThePendingActionBehindTheHumanCode() {
        let service = ConfirmationService(clock: MockClock(Self.time))
        let first = service.issue(kind: .clean, actionHash: "one")
        let second = service.issue(kind: .clean, actionHash: "two")
        let firstCode = service.pending(for: first.token)?.code ?? ""

        service.cancel(code: firstCode)

        XCTAssertNil(service.pending(for: first.token))
        XCTAssertNotNil(service.pending(for: second.token), "another code's request is untouched")
        service.cancel(code: "GLZ-XXXX") // unknown code: no-op, must not throw
        XCTAssertNotNil(service.pending(for: second.token))
    }

    func testIssuingDropsAlreadyExpiredPendings() {
        let clock = MockClock(Self.time)
        let service = ConfirmationService(clock: clock)
        let old = service.issue(kind: .clean, actionHash: "old")

        clock.advance(by: 601)
        _ = service.issue(kind: .clean, actionHash: "new")

        XCTAssertNil(service.pending(for: old.token), "expired pendings do not accumulate in a long-running server")
    }

    func testThePlanHashIgnoresItemOrderAndDependsOnPathAndSize() {
        let first = item("/first", 10)
        let second = item("/second", 20)

        XCTAssertEqual(ConfirmationService.planHash(of: [first, second]), ConfirmationService.planHash(of: [second, first]))
        XCTAssertNotEqual(ConfirmationService.planHash(of: [first, second]), ConfirmationService.planHash(of: [first]))
        XCTAssertNotEqual(ConfirmationService.planHash(of: [first]), ConfirmationService.planHash(of: [item("/first", 11)]))
        XCTAssertEqual(ConfirmationService.planHash(of: []).count, 64, "SHA-256 hex")
    }
}
