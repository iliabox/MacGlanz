// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzClean
import MacGlanzCore
import MacGlanzSystem

/// The popover's strings and figures in MacGlanz's language (REQ-UI-12). The agent is a bundle of its
/// own, so macOS would otherwise choose by the agent's settings and not by those of the app.
struct AgentText {
    private let bundle: Bundle
    private let locale: Locale

    init(language: AppLanguage = .ofApp(pinned: Self.pinnedLanguage)) {
        // Xcode (project.yml) builds the agent as an app, with the strings in its own resources.
        #if SWIFT_PACKAGE
        let resources = Bundle.module
        #else
        let resources = Bundle.main
        #endif
        // The compiled folder's name can differ in case from the code ("pt-pt.lproj").
        let folder = resources.localizations.first { $0.caseInsensitiveCompare(language.rawValue) == .orderedSame }
        bundle = folder.flatMap { resources.path(forResource: $0, ofType: "lproj") }.flatMap(Bundle.init(path:)) ?? resources
        // The user's region and formats, in the chosen language.
        var components = Locale.Components(locale: .current)
        components.languageComponents = Locale.Language.Components(identifier: language.rawValue)
        locale = Locale(components: components)
    }

    /// What the managed config pins, else a `defaults write` language the person has not replaced
    /// (SPEC-020): the app applies either to its own process only, so the agent reads the same sources.
    private static var pinnedLanguage: AppLanguage? {
        let reader = LayeredManagedConfigReader(
            file: FileManagedConfigReader(store: FileManagerFileStore()), preferences: SystemManagedPreferences()
        )
        if let pinned = reader.managedConfig()?.language { return pinned }
        let written = reader.preferenceDefaults.language
        guard written != nil else { return nil }
        return DefaultsPreferencesStore.shared(defaults: reader.preferenceDefaults).language
    }

    func loc(_ key: String.LocalizationValue) -> String {
        String(localized: key, bundle: bundle, locale: locale)
    }

    func bytes(_ count: Int64) -> String {
        count.formatted(.byteCount(style: .file).locale(locale))
    }

    func percent(_ share: Double) -> String {
        share.formatted(.percent.precision(.fractionLength(0)).locale(locale))
    }
}
