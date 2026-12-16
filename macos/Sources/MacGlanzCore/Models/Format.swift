// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

extension Int64 {
    /// Human-readable size in the user's locale, e.g. "4.2 GB" / "4,2 ГБ".
    public var byteString: String {
        formatted(.byteCount(style: .file))
    }
}
