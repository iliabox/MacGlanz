// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore

/// The startup disk and the mounted disks a person can browse (SPEC-005 REQ-STO-04).
struct MountedVolumes: VolumeListing {
    func mountedVolumes() -> [StorageVolume] {
        let keys: [URLResourceKey] = [.volumeLocalizedNameKey, .volumeIsBrowsableKey, .volumeIsRootFileSystemKey]
        let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: [.skipHiddenVolumes]) ?? []
        return urls.compactMap { url in
            guard let values = try? url.resourceValues(forKeys: Set(keys)), values.volumeIsBrowsable ?? false else { return nil }
            let isStartup = values.volumeIsRootFileSystem ?? false
            return StorageVolume(url: url, name: values.volumeLocalizedName ?? url.lastPathComponent, isStartup: isStartup)
        }
        .sorted { $0.isStartup && !$1.isStartup }
    }
}
