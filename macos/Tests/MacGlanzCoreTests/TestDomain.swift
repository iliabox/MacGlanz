// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// A throwaway preferences domain. It is named by a path in the temporary folder, where macOS then
/// keeps its file: a plain name leaves an empty file in ~/Library/Preferences for every run.
enum TestDomain {
    static func make() -> String {
        FileManager.default.temporaryDirectory.appending(component: "macglanz-tests-\(UUID().uuidString)")
            .path(percentEncoded: false)
    }
}
