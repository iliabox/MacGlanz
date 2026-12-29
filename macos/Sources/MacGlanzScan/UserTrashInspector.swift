// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// Size of `~/.Trash`, read only (SPEC-004 REQ-JNK-05).
public struct UserTrashInspector: TrashInspecting {
    private let fileSystem: any FileAttributesReading & DirectoryListing
    private let index: any DiskIndexing
    private let homeDirectory: URL

    public init(fileSystem: any FileAttributesReading & DirectoryListing, index: any DiskIndexing, homeDirectory: URL) {
        self.fileSystem = fileSystem
        self.index = index
        self.homeDirectory = homeDirectory
    }

    public func trashSize() -> Int64? {
        let trash = homeDirectory.appending(component: ".Trash", directoryHint: .isDirectory)
        do {
            _ = try fileSystem.contentsOfDirectory(at: trash)
        } catch MacGlanzError.notFound {
            return 0
        } catch {
            return nil
        }
        return index.size(of: trash)
    }

    public func contains(_ trashURL: URL) -> Bool {
        (try? fileSystem.attributes(of: trashURL)) != nil
    }
}
