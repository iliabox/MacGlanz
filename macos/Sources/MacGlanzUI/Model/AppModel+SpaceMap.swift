// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import CoreGraphics
import Foundation
import MacGlanzCore

/// A place the Space Map can start from: the home folder or a disk.
public struct SpaceMapTarget: Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let url: URL
    public let symbol: String
}

public enum SpaceMapPhase: Equatable, Sendable {
    case idle
    case building
    case ready
}

/// The Space Map (SPEC-005 REQ-STO-01/04/05). Owner decisions: it starts at the home folder
/// with a menu of disks; a box offers Quick Look, Reveal in Finder, Add to Ignore List and
/// Move to Trash (confirmed, through the Cleaner, with Undo); protected boxes are never moved.
extension AppModel {
    static let homeTargetID = "home"

    public var spaceMapTargets: [SpaceMapTarget] {
        guard let services else { return [] }
        // App Store edition: only the chosen folders can be read (SPEC-023).
        if let grants = services.folderGrants {
            return grants.grants.compactMap { grant in
                guard case .ready(let url) = grants.status(of: grant) else { return nil }
                return SpaceMapTarget(id: "folder-\(grant.id)", title: grant.displayName, url: url, symbol: "folder")
            }
        }
        let home = SpaceMapTarget(id: Self.homeTargetID, title: loc("Home"), url: services.homeDirectory, symbol: "house")
        return [home] + services.volumes.mountedVolumes().map { volume in
            SpaceMapTarget(
                id: volume.id, title: volume.name, url: volume.url,
                symbol: volume.isStartup ? "internaldrive" : "externaldrive"
            )
        }
    }

    public var selectedSpaceMapTarget: SpaceMapTarget? {
        let targets = spaceMapTargets
        return targets.first { $0.id == spaceMapTargetID } ?? targets.first
    }

    /// The folder the map shows now: the last one opened, or the root.
    public var currentSpaceNode: SpaceNode? { spaceMapTrail.last ?? spaceMap?.root }

    /// The path bar: the root, then every folder opened below it.
    public var spaceMapCrumbs: [SpaceNode] { (spaceMap.map { [$0.root] } ?? []) + spaceMapTrail }

    public func selectSpaceMapTarget(_ id: SpaceMapTarget.ID) {
        spaceMapTargetID = id
        spaceMap = nil
        spaceMapTrail = []
        spaceMapWarnings = []
        spaceMapPhase = .idle
    }

    public func startBuildingSpaceMap() {
        guard spaceMapPhase != .building else { return }
        Task { await buildSpaceMap() }
    }

    public func buildSpaceMap() async {
        guard let services, let target = selectedSpaceMapTarget, spaceMapPhase != .building else { return }
        spaceMapPhase = .building
        let map = await services.spaceMapBuilder.build(root: target.url)
        spaceMap = map
        spaceMapTrail = []
        spaceMapWarnings = map.warnings
        spaceMapPhase = .ready
    }

    public func startOpeningSpaceNode(_ node: SpaceNode) {
        Task { await openSpaceNode(node) }
    }

    /// Opens a folder. One below the map's detail depth has no children yet and is built now.
    public func openSpaceNode(_ node: SpaceNode) async {
        guard let services, node.canOpen, spaceMapPhase == .ready else { return }
        guard node.children.isEmpty, node.size > 0 else {
            spaceMapTrail.append(node)
            return
        }
        spaceMapPhase = .building
        let map = await services.spaceMapBuilder.build(root: node.path)
        spaceMapWarnings += map.warnings
        spaceMapTrail.append(map.root)
        spaceMapPhase = .ready
    }

    /// Goes back to the folder at `index` in `spaceMapCrumbs` (0 is the root).
    public func showSpaceCrumb(_ index: Int) {
        spaceMapTrail = Array(spaceMapTrail.prefix(max(0, index)))
    }

    public func spaceTiles(in bounds: CGRect) -> [TreemapTile] {
        let children = currentSpaceNode?.children ?? []
        return TreemapLayout.tiles(for: children.map { ($0.id, $0.size) }, in: bounds)
    }

    public func revealSpaceNode(_ node: SpaceNode) {
        guard !isFolded(node) else { return }
        services?.filePresenter.reveal([node.path])
    }

    public func quickLookSpaceNode(_ node: SpaceNode) {
        guard !isFolded(node) else { return }
        services?.filePresenter.preview([node.path])
    }

    /// Adds the box to the ignore list and takes it off the map. Nothing happens to the files.
    public func ignoreSpaceNode(_ node: SpaceNode) {
        guard let services, !isFolded(node), !isCleaning else { return }
        do {
            try services.ignoreStore.add(path: node.path)
        } catch {
            scanWarnings.append(loc("The ignore list could not be saved."))
            return
        }
        removeFromSpaceMap([node.path])
        applyIgnoreList()
    }

    public func canMoveSpaceNodeToTrash(_ node: SpaceNode) -> Bool {
        services != nil && !node.isProtected && !isFolded(node) && !isCleaning && !isScanning
    }

    public func requestMoveSpaceNodeToTrash(_ node: SpaceNode) {
        guard canMoveSpaceNodeToTrash(node) else { return }
        // A check moves nothing, so it needs no question.
        if isDryRun { return startMovingSpaceItemToTrash(path: node.id) }
        pendingConfirmation = PendingConfirmation(
            kind: .moveSpaceItemToTrash(path: node.id),
            title: loc("Move “\(node.name)” to the Trash?"),
            message: loc("It will free \(node.size.byteString). You can put it back with Undo or from History."),
            confirmTitle: loc("Move to Trash"),
            isDestructive: false
        )
    }

    public func startMovingSpaceItemToTrash(path: String) {
        guard services != nil, !isScanning, !isCleaning else { return }
        Task { await moveSpaceItemToTrash(path: path) }
    }

    /// The user has confirmed; the Cleaner still checks every path (SPEC-001).
    public func moveSpaceItemToTrash(path: String) async {
        guard let services, let node = spaceNode(id: path), canMoveSpaceNodeToTrash(node) else { return }
        await moveToTrash([ScanItem(path: node.path, size: node.size, category: .other)], using: services)
    }

    /// Called when a clean finishes: what went to the Trash leaves the map.
    func removeFromSpaceMap(_ paths: [URL]) {
        guard var map = spaceMap, !paths.isEmpty else { return }
        for path in paths {
            map = SpaceMap(root: map.root.removing(path), warnings: map.warnings)
            spaceMapTrail = spaceMapTrail
                .prefix { !PathMath.isSameOrDescendant($0.path, of: path) }
                .map { $0.removing(path) }
        }
        spaceMap = map
    }

    /// The box with this id in the map or in a folder opened below it.
    private func spaceNode(id: String) -> SpaceNode? {
        ([spaceMap?.root].compactMap { $0 } + spaceMapTrail).lazy.compactMap { $0.find(id) }.first
    }

    private func isFolded(_ node: SpaceNode) -> Bool {
        if case .others = node.kind { return true }
        return false
    }
}

private extension SpaceNode {
    func find(_ target: String) -> SpaceNode? {
        if id == target { return self }
        guard PathMath.isSameOrDescendant(target, of: id) else { return nil }
        return children.lazy.compactMap { $0.find(target) }.first
    }
}
