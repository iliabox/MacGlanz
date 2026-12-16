// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// The default rule files shipped with the app (REQ-JNK-02). They are a copy of the
/// repository's `rules/` folder; `BundledRulesTests` fails if the two ever differ.
public enum BundledRules {
    public static var directory: URL? {
        Bundle.module.url(forResource: "rules", withExtension: nil)
    }

    public static func load(fileSystem: any FileSystemProviding, homeDirectory: URL) throws -> RuleSet {
        guard let directory else {
            throw RuleError.invalidFile(source: "rules", reason: "the bundled rules folder is missing")
        }
        return try RuleSet.load(directory: directory, fileSystem: fileSystem, homeDirectory: homeDirectory)
    }
}
