// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import CoreGraphics
import Foundation
import MacGlanzCore
import Observation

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

/// The Space Map (SPEC-005): which disk, the built map and the folders opened in it.
@MainActor
@Observable
public final class SpaceMapModel: ItemListingFeature {
    struct Dependencies {
        let builder: any SpaceMapBuilding
        let volumes: any VolumeListing
        /// Set in the App Store edition: only the chosen folders can be read (SPEC-023).
        let grants: FolderGrantStore?
        let homeDirectory: URL
        let filePresenter: any FilePresenting
        let ignoreStore: any IgnoreListStore
    }

    public internal(set) var spaceMapTargetID: SpaceMapTarget.ID?
    public internal(set) var spaceMapPhase: SpaceMapPhase = .idle
    public internal(set) var spaceMap: SpaceMap?
    /// Folders opened below the map's root, outermost first.
    public internal(set) var spaceMapTrail: [SpaceNode] = []
    public internal(set) var spaceMapWarnings: [String] = []
    /// Runs after a box was added to the ignore list: the other lists hide it too.
    @ObservationIgnored var didIgnore: @MainActor () -> Void = {}
    private let session: CleanSession
    private let dependencies: Dependencies?

    init(session: CleanSession, _ dependencies: Dependencies?) {
        self.session = session
        self.dependencies = dependencies
    }

    static let homeTargetID = "home"

    public var spaceMapTargets: [SpaceMapTarget] {
        guard let dependencies else { return [] }
        // App Store edition: only the chosen folders can be read (SPEC-023).
        if let grants = dependencies.grants {
            return grants.grants.compactMap { grant in
                guard case .ready(let url) = grants.status(of: grant) else { return nil }
                return SpaceMapTarget(id: "folder-\(grant.id)", title: grant.displayName, url: url, symbol: "folder")
            }
        }
        let home = SpaceMapTarget(id: Self.homeTargetID, title: loc("Home"), url: dependencies.homeDirectory, symbol: "house")
        return [home] + dependencies.volumes.mountedVolumes().map { volume in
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
        guard let dependencies, let target = selectedSpaceMapTarget, spaceMapPhase != .building else { return }
        spaceMapPhase = .building
        let map = await dependencies.builder.build(root: target.url)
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
        guard let dependencies, node.canOpen, spaceMapPhase == .ready else { return }
        guard node.children.isEmpty, node.size > 0 else {
            spaceMapTrail.append(node)
            return
        }
        spaceMapPhase = .building
        let map = await dependencies.builder.build(root: node.path)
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
        dependencies?.filePresenter.reveal([node.path])
    }

    public func quickLookSpaceNode(_ node: SpaceNode) {
        guard !isFolded(node) else { return }
        dependencies?.filePresenter.preview([node.path])
    }

    /// Adds the box to the ignore list and takes it off the map. Nothing happens to the files.
    public func ignoreSpaceNode(_ node: SpaceNode) {
        guard let dependencies, !isFolded(node), !session.isCleaning else { return }
        do {
            try dependencies.ignoreStore.add(path: node.path)
        } catch {
            session.warnings.append(loc("The ignore list could not be saved."))
            return
        }
        itemsRemoved([node.path])
        didIgnore()
    }

    public func canMoveSpaceNodeToTrash(_ node: SpaceNode) -> Bool {
        session.canStart && !node.isProtected && !isFolded(node)
    }

    public func requestMoveSpaceNodeToTrash(_ node: SpaceNode) {
        guard canMoveSpaceNodeToTrash(node) else { return }
        session.ask({
            PendingConfirmation(
                kind: .moveSpaceItemToTrash(path: node.id),
                title: loc("Move “\(node.name)” to the Trash?"),
                message: loc("It will free \(node.freeableSize.byteString). You can put it back with Undo or from History."),
                confirmTitle: loc("Move to Trash"),
                isDestructive: false
            )
        }, unlessDryRun: { startMovingSpaceItemToTrash(path: node.id) })
    }

    public func startMovingSpaceItemToTrash(path: String) {
        guard session.canStart else { return }
        Task { await moveSpaceItemToTrash(path: path) }
    }

    /// The user has confirmed; the Cleaner still checks every path (SPEC-001).
    public func moveSpaceItemToTrash(path: String) async {
        guard let node = spaceNode(id: path), canMoveSpaceNodeToTrash(node) else { return }
        await session.move([ScanItem(path: node.path, size: node.freeableSize, category: .other, diskSize: node.size)])
    }

    /// What came back shows on the map again.
    func itemsRestored() async {
        if spaceMap != nil { await buildSpaceMap() }
    }

    /// What went to the Trash leaves the map.
    func itemsRemoved(_ paths: [URL]) {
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
