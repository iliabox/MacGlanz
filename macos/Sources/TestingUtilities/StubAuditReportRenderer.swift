// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import Synchronization

/// A fake PDF renderer for tests: records the documents it was asked to render and returns
/// programmed bytes. Every test creates its own instance.
public final class StubAuditReportRenderer: AuditReportRendering, @unchecked Sendable {
    private let state = Mutex<[AuditReportDocument]>([])
    public var pdfBytes: Data = Data("%PDF-fake".utf8)

    public init() {}

    public var rendered: [AuditReportDocument] { state.withLock { $0 } }

    public func renderPDF(_ document: AuditReportDocument) throws -> Data {
        state.withLock { $0.append(document) }
        return pdfBytes
    }
}
