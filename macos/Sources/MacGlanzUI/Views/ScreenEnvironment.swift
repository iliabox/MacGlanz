// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import SwiftUI

extension View {
    /// Puts every screen's model into the environment: a view asks only for the ones it shows.
    /// The coordinator itself is for the window's shell.
    public func appModels(_ model: AppModel) -> some View {
        environment(\.workFeed, model.workFeed)
            .environment(model)
            .environment(model.session)
            .environment(model.smartScan)
            .environment(model.navigation)
            .environment(model.paths)
            .environment(model.cleanup)
            .environment(model.largeFiles)
            .environment(model.shredder)
            .environment(model.storageMap)
            .environment(model.duplicates)
            .environment(model.similarPhotos)
            .environment(model.applications)
            .environment(model.orphans)
            .environment(model.loginItems)
            .environment(model.privacy)
            .environment(model.performance)
            .environment(model.cloud)
            .environment(model.pastCleans)
            .environment(model.diskHistory)
            .environment(model.disk)
            .environment(model.trash)
            .environment(model.activityLog)
            .environment(model.agentRequests)
            .environment(model.settings)
            .environment(model.folders)
            .environment(model.scheduler)
            .environment(model.menuBar)
    }
}
