// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import Synchronization

/// Agent policies as a JSON file in Application Support (SPEC-016 REQ-MCP-13): created by
/// `macglanz-cli policy allow`, listed by `policy list`, revoked by `policy revoke`. A damaged file
/// is never overwritten: changes are refused until the user fixes or removes it.
public final class FileAgentPolicyStore: AgentPolicyStoring {
    private struct State {
        var list: [AgentPolicy] = []
        var loadError: String?
    }

    private let fileURL: URL
    private let store: any FileStore
    private let state: Mutex<State>

    public init(fileURL: URL, store: any FileStore) {
        self.fileURL = fileURL
        self.store = store
        state = Mutex(Self.load(fileURL, store: store))
    }

    /// `~/Library/Application Support/<bundle id>/agent-policies.json`.
    public static func defaultLocation(bundleID: String = "dev.aistra.macglanz") -> URL {
        URL.applicationSupportDirectory
            .appending(component: bundleID, directoryHint: .isDirectory)
            .appending(component: "agent-policies.json", directoryHint: .notDirectory)
    }

    public func policies() throws -> [AgentPolicy] {
        try state.withLock { state in
            if let loadError = state.loadError {
                throw CocoaError(.fileReadCorruptFile, userInfo: [NSLocalizedDescriptionKey: loadError])
            }
            return state.list
        }
    }

    public func add(_ policy: AgentPolicy) throws {
        try change { $0 + [policy] }
    }

    public func revoke(id: UUID, at date: Date) throws {
        try change { list in
            guard let index = list.firstIndex(where: { $0.id == id }) else { return list }
            var changed = list
            changed[index] = list[index].revoked(at: date)
            return changed
        }
    }

    public func activePolicy(id: UUID) throws -> AgentPolicy? {
        try policies().first { $0.id == id && $0.isActive }
    }

    private func change(_ transform: ([AgentPolicy]) -> [AgentPolicy]) throws {
        try state.withLock { state in
            if let loadError = state.loadError {
                throw CocoaError(.fileReadCorruptFile, userInfo: [NSLocalizedDescriptionKey: loadError])
            }
            let changed = transform(state.list)
            try save(changed)
            state.list = changed
        }
    }

    private static func load(_ fileURL: URL, store: any FileStore) -> State {
        guard store.exists(fileURL) else { return State() }
        do {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return State(list: try decoder.decode([AgentPolicy].self, from: try store.data(contentsOf: fileURL)))
        } catch {
            return State(loadError: "The agent policies at \(fileURL.path(percentEncoded: false)) cannot be read: \(error)")
        }
    }

    private func save(_ list: [AgentPolicy]) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try store.createDirectory(at: fileURL.deletingLastPathComponent())
        try store.write(encoder.encode(list), to: fileURL)
    }
}
