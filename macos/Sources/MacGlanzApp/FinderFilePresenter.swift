// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import MacGlanzCore
import Quartz

/// Reveal in Finder and Quick Look for the Large Files menu (SPEC-005). Both only show files.
@MainActor
final class FinderFilePresenter: FilePresenting {
    private let quickLook = QuickLookSource()

    func reveal(_ urls: [URL]) {
        NSWorkspace.shared.activateFileViewerSelecting(urls)
    }

    func preview(_ urls: [URL]) {
        guard !urls.isEmpty, let panel = QLPreviewPanel.shared() else { return }
        quickLook.urls = urls
        panel.dataSource = quickLook
        panel.reloadData()
        panel.makeKeyAndOrderFront(nil)
    }
}

/// The files the Quick Look panel shows.
@MainActor
private final class QuickLookSource: NSObject, QLPreviewPanelDataSource {
    var urls: [URL] = []

    nonisolated func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        MainActor.assumeIsolated { urls.count }
    }

    nonisolated func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
        MainActor.assumeIsolated { urls[index] as NSURL }
    }
}
