// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// The one source of "now" (docs/05): production wires `SystemClock`, tests inject a mock.
public protocol Clock: Sendable {
    func now() -> Date
}

/// The real clock. Infrastructure adapter; the only non-test place that calls `Date()`.
public struct SystemClock: Clock {
    public init() {}

    public func now() -> Date { Date() }
}
