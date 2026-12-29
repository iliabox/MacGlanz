// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import MacGlanzCore
import SwiftUI

/// Storage (SPEC-005): the Space Map, the Large Files list and Duplicates, one tab each.
struct StorageView: View {
    private enum Tab: Hashable {
        case map
        case files
        case duplicates
    }

    @State private var tab = Tab.map
    private let edition = EditionFeatures()

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            PageHeader(
                title: loc("Storage"),
                subtitle: edition.storageSubtitle
            ) {
                Picker(loc("View"), selection: $tab) {
                    Text(loc("Space Map")).tag(Tab.map)
                    Text(loc("Large Files")).tag(Tab.files)
                    Text(loc("Duplicates")).tag(Tab.duplicates)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
            switch tab {
            case .map: SpaceMapView()
            case .files: LargeFilesView()
            case .duplicates: DuplicatesView()
            }
        }
        .padding(24)
    }
}

/// The Space Map (SPEC-005 REQ-STO-01/04/05): a treemap of the chosen folder or disk. Click a
/// folder to open it; the context menu offers Quick Look, Reveal, Ignore and Move to Trash.
struct SpaceMapView: View {
    @Environment(SpaceMapModel.self) private var storageMap
    private let edition = EditionFeatures()

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            PageHeader(
                title: loc("Space Map"),
                subtitle: loc("See what takes space. Click a folder to open it.")
            ) {
                targetMenu
                Button(loc("Build Map"), systemImage: "square.grid.3x3.square") { storageMap.startBuildingSpaceMap() }
                    .buttonStyle(.glassProminent)
                    .disabled(storageMap.spaceMapPhase == .building)
            }
            CleanResultBanner()
            if storageMap.spaceMapPhase == .ready, storageMap.currentSpaceNode != nil {
                pathBar
            }
            content
            if !storageMap.spaceMapWarnings.isEmpty {
                Label(loc("Some folders could not be read."), systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(24)
    }

    private var targetMenu: some View {
        Picker(
            edition.spaceMapTargetLabel,
            selection: Binding(
                get: { storageMap.selectedSpaceMapTarget?.id ?? "" },
                set: { storageMap.selectSpaceMapTarget($0) }
            )
        ) {
            ForEach(storageMap.spaceMapTargets) { target in
                Label(target.title, systemImage: target.symbol).tag(target.id)
            }
        }
        .fixedSize()
    }

    private var pathBar: some View {
        HStack(spacing: 4) {
            ForEach(Array(storageMap.spaceMapCrumbs.enumerated()), id: \.element.id) { index, node in
                if index > 0 {
                    Image(systemName: "chevron.right")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                Button(index == 0 ? (storageMap.selectedSpaceMapTarget?.title ?? node.name) : node.name) {
                    storageMap.showSpaceCrumb(index)
                }
                .buttonStyle(.borderless)
                .disabled(index == storageMap.spaceMapCrumbs.count - 1)
            }
            Spacer(minLength: 8)
            if let node = storageMap.currentSpaceNode {
                Text(node.size.byteString)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
        .font(.callout)
    }

    @ViewBuilder
    private var content: some View {
        switch storageMap.spaceMapPhase {
        case .idle:
            ContentUnavailableView {
                Label(loc("Build a map of \(storageMap.selectedSpaceMapTarget?.title ?? "")"), systemImage: "square.grid.3x3.square")
            } description: {
                Text(loc("MacGlanz only reads folder sizes. Nothing is changed."))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .building:
            LoadingView(title: loc("Building the map…"))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .ready:
            if storageMap.currentSpaceNode?.children.isEmpty ?? true {
                ContentUnavailableView(loc("This folder is empty."), systemImage: "folder")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                TreemapView()
            }
        }
    }
}

/// The boxes of the current folder, laid out by `TreemapLayout`.
private struct TreemapView: View {
    @Environment(SpaceMapModel.self) private var storageMap

    var body: some View {
        GeometryReader { proxy in
            let nodes = Dictionary(
                (storageMap.currentSpaceNode?.children ?? []).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }
            )
            ZStack(alignment: .topLeading) {
                ForEach(storageMap.spaceTiles(in: CGRect(origin: .zero, size: proxy.size))) { tile in
                    if let node = nodes[tile.id] {
                        TreemapTileView(node: node, size: tile.rect.size)
                            .offset(x: tile.rect.minX, y: tile.rect.minY)
                    }
                }
            }
        }
        .clipShape(.rect(cornerRadius: 16, style: .continuous))
    }
}

private struct TreemapTileView: View {
    @Environment(CleanSession.self) private var session
    @Environment(SpaceMapModel.self) private var storageMap
    let node: SpaceNode
    let size: CGSize

    var body: some View {
        RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(fill)
            .overlay(alignment: .topLeading) { label }
            .padding(1.5)
            .frame(width: size.width, height: size.height)
            .contentShape(.rect)
            .onTapGesture { storageMap.startOpeningSpaceNode(node) }
            .help("\(PathMath.path(of: node.path)) · \(node.size.byteString)")
            .contextMenu { menu }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(title), \(node.size.byteString)")
            .accessibilityAddTraits(.isButton)
    }

    private var isFolded: Bool {
        if case .others = node.kind { return true }
        return false
    }

    private var title: String {
        if case let .others(count) = node.kind { return loc("Smaller items (\(count))") }
        return node.name
    }

    private var fill: Color {
        switch node.kind {
        case .directory: Color.accentColor.opacity(node.isProtected ? 0.25 : 0.45)
        case .package: Color.purple.opacity(0.4)
        case .file: Color.secondary.opacity(node.isProtected ? 0.2 : 0.35)
        case .others: Color.secondary.opacity(0.15)
        }
    }

    @ViewBuilder
    private var label: some View {
        if size.width > 70, size.height > 34 {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    if node.isProtected, !isFolded {
                        Image(systemName: "lock.fill")
                            .accessibilityLabel(loc("Protected: MacGlanz never moves this."))
                    }
                    Text(title)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .font(.caption.weight(.semibold))
                Text(node.size.byteString)
                    .font(.caption2)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .padding(6)
        }
    }

    @ViewBuilder
    private var menu: some View {
        if node.canOpen {
            Button(loc("Open")) { storageMap.startOpeningSpaceNode(node) }
        }
        if !isFolded {
            Button(loc("Quick Look")) { storageMap.quickLookSpaceNode(node) }
            Button(loc("Reveal in Finder")) { storageMap.revealSpaceNode(node) }
            Divider()
            Button(session.moveFilesActionTitle) { storageMap.requestMoveSpaceNodeToTrash(node) }
                .disabled(!storageMap.canMoveSpaceNodeToTrash(node))
            Button(loc("Add to Ignore List")) { storageMap.ignoreSpaceNode(node) }
        }
    }
}
