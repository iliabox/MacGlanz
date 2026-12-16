// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Looks up a UI string in this module's String Catalog (7 languages: en, uk, pt-PT, es, fr, de, it — REQ-UI-12).
func loc(_ key: String.LocalizationValue) -> String {
    String(localized: key, bundle: .module)
}

extension Int64 {
    static let gigabyte: Int64 = 1_000_000_000
    static let megabyte: Int64 = 1_000_000
}
