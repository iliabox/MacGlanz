// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// `macglanz-cli duplicates` (SPEC-011 REQ-CLI-01): the app's duplicate finder (SPEC-006), read only.
struct DuplicatesCommand {
    struct Dependencies {
        let console: any Console
        let duplicateFinder: (any DuplicateFinding)?
        let homeDirectory: URL
    }

    let dependencies: Dependencies

    func run(_ options: DuplicatesOptions) async throws -> ExitCode {
        guard let finder = dependencies.duplicateFinder else {
            throw CommandFailure.runtime("The duplicate finder is not available in this build.")
        }
        let roots = options.root.map { [$0] } ?? [dependencies.homeDirectory]
        let result = await finder.findDuplicates(
            ScanContext(roots: roots, minSize: options.minSize, trigger: .user)
        ) { _ in }
        CLIText.warnings(result.warnings, to: dependencies.console)
        dependencies.console.write(options.json ? try CLIJSON.encode(GroupsDTO(result)) : table(result))
        return .success
    }

    private func table(_ result: DuplicateResult) -> String {
        let rows = result.groups.map { group in
            let copies = group.copies.map { CLIText.path($0) }.joined(separator: "\n  ")
            return "\(CLIText.size(group.size))  kept: \(CLIText.path(group.original))\n  copies:\n  \(copies)"
        }
        let reclaimable = result.groups.reduce(0) { $0 + $1.reclaimableBytes }
        return rows.map { $0 + "\n" }.joined()
            + "\(CLIText.count(result.groups.count, "group")), \(CLIText.size(reclaimable)) reclaimable\n"
    }
}

/// JSON shape of the duplicates result (URLs as paths, so scripts can read it).
private struct GroupsDTO: Encodable {
    let groups: [GroupDTO]
    let warnings: [String]

    init(_ result: DuplicateResult) {
        groups = result.groups.map { GroupDTO($0) }
        warnings = result.warnings
    }
}

private struct GroupDTO: Encodable {
    let size: Int64
    let original: String
    let copies: [String]
    /// At least what removing every copy frees; less than size times copies for clones.
    let reclaimableBytes: Int64

    init(_ group: DuplicateGroup) {
        size = group.size
        original = CLIText.path(group.original)
        copies = group.copies.map(CLIText.path)
        reclaimableBytes = group.reclaimableBytes
    }
}
