// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Looks up a UI string in this module's String Catalog (7 languages: en, uk, pt-PT, es, fr, de, it — REQ-UI-12).
func loc(_ key: String.LocalizationValue) -> String {
    String(localized: key, bundle: .module, locale: uiLocale)
}

/// The user's region and formats in the language the strings are shown in. Plural forms follow this
/// locale: without it Ukrainian text would take the English forms ("2 файлів").
private let uiLocale = Locale.showing(Bundle.module.preferredLocalizations.first ?? "en")

extension Locale {
    /// The current locale with another language.
    static func showing(_ language: String) -> Locale {
        var components = Locale.Components(locale: .current)
        components.languageComponents = Locale.Language.Components(identifier: language)
        return Locale(components: components)
    }
}

extension Int64 {
    static let gigabyte: Int64 = 1_000_000_000
    static let megabyte: Int64 = 1_000_000
}
