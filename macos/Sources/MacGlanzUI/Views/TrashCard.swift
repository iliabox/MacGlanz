// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import SwiftUI

/// The Trash on System Junk (SPEC-004 REQ-JNK-05, owner decision): its size and a button that
/// opens it in Finder. MacGlanz never empties the Trash; macOS does.
struct TrashCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 14) {
            SymbolTile(symbol: "trash", tint: .gray)
            VStack(alignment: .leading, spacing: 2) {
                Text(loc("Trash"))
                    .font(.body.weight(.semibold))
                Text(loc("MacGlanz never empties the Trash. Open it in Finder, where macOS empties it."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 12)
            Text(sizeText)
                .font(.body.weight(.semibold))
                .monospacedDigit()
                .help(model.trash.trashSize == nil ? loc("The Trash size can be read with Full Disk Access.") : "")
            Button(loc("Open Trash in Finder")) { model.trash.openTrash() }
                .buttonStyle(.glass)
                .disabled(model.dependencies == nil)
        }
        .card(padding: 14)
    }

    private var sizeText: String {
        model.trash.trashSize?.byteString ?? "—"
    }
}
