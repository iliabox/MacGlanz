// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import MacGlanzSystem
import Synchronization
import XCTest

/// SPEC-018 REQ-CLD-04/05: eviction goes through `/usr/bin/brctl evict <path>` — fixed binary,
/// one argument, no shell — and a refusal surfaces as `evictFailed`. The real process is
/// never started in tests: the runner is injected.
final class BrctlEvictorTests: XCTestCase {
    private struct Call: Equatable {
        let executable: String
        let arguments: [String]
    }

    /// Records runner calls; fresh instance per test, lock-guarded.
    private final class CallRecorder: @unchecked Sendable {
        private let state = Mutex<[Call]>([])
        func record(_ executable: String, _ arguments: [String]) {
            state.withLock { $0.append(Call(executable: executable, arguments: arguments)) }
        }
        var calls: [Call] { state.withLock { $0 } }
    }

    func testEvictCallsBrctlWithExactlyTheItem() throws {
        let recorder = CallRecorder()
        let evictor = BrctlEvictor { executable, arguments in
            recorder.record(executable, arguments)
            return 0
        }
        try evictor.evict(URL(filePath: "/Users/test/iCloud/a.pdf"))
        XCTAssertEqual(recorder.calls, [Call(executable: "/usr/bin/brctl", arguments: ["evict", "/Users/test/iCloud/a.pdf"])])
    }

    func testNonZeroExitThrowsEvictFailed() {
        let evictor = BrctlEvictor { _, _ in 1 }
        XCTAssertThrowsError(try evictor.evict(URL(filePath: "/Users/test/iCloud/b.pdf"))) { error in
            XCTAssertEqual(
                error as? MacGlanzError,
                .evictFailed(URL(filePath: "/Users/test/iCloud/b.pdf"), underlying: "brctl exited 1")
            )
        }
    }

    func testRunnerErrorPropagates() {
        let evictor = BrctlEvictor { _, _ in throw CocoaError(.fileReadNoSuchFile) }
        XCTAssertThrowsError(try evictor.evict(URL(filePath: "/Users/test/iCloud/c.pdf")))
    }
}
