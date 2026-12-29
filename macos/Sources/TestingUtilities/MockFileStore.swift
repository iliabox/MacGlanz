// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import Synchronization

/// A fake file tree for tests: no real file is ever read or written. Every test creates its
/// own instance, records the calls it receives and returns programmed contents.
public final class MockFileStore: FileStore, @unchecked Sendable {
    public enum Node: Sendable, Equatable {
        case file(size: Int64, modifiedAt: Date?)
        case fileData(Data)
        case directory
        case unreadableDirectory
        case symbolicLink
    }

    /// One recorded overwrite.
    public struct OverwriteCall: Sendable, Equatable {
        public let url: URL
        public let size: Int64
        public let passes: Int

        public init(url: URL, size: Int64, passes: Int) {
            self.url = url
            self.size = size
            self.passes = passes
        }
    }

    private struct State {
        var nodes: [String: Node] = ["/": .directory]
        var written: [(url: URL, data: Data)] = []
        var appended: [(url: URL, data: Data)] = []
        var removed: [URL] = []
        var moved: [(from: URL, to: URL)] = []
        var trashed: [URL] = []
        var overwritten: [OverwriteCall] = []
        var failWrites = false
        var identities: [String: FileIdentity] = [:]
        var freeableLimits: [String: Int64] = [:]
        var clones: [String: CloneIdentity] = [:]
        var hardLinked: Set<String> = []
        var sparse: Set<String> = []
        var volumes: Set<String> = []
        var logicalSizes: [String: Int64] = [:]
    }

    private let state = Mutex(State())

    public init() {}

    // MARK: - Recorded calls

    public var written: [(url: URL, data: Data)] { state.withLock { $0.written } }
    public var appended: [(url: URL, data: Data)] { state.withLock { $0.appended } }
    public var removed: [URL] { state.withLock { $0.removed } }
    public var moved: [(from: URL, to: URL)] { state.withLock { $0.moved } }
    public var trashed: [URL] { state.withLock { $0.trashed } }
    public var overwritten: [OverwriteCall] { state.withLock { $0.overwritten } }

    /// When on, every write/append throws (an unwritable location).
    public var failWrites: Bool {
        get { state.withLock { $0.failWrites } }
        set { state.withLock { $0.failWrites = newValue } }
    }

    // MARK: - Tree building (test setup)

    public func addFile(_ path: String, size: Int64, modifiedAt: Date? = nil) {
        add(path, .file(size: size, modifiedAt: modifiedAt))
    }

    /// A file whose content is not downloaded: nothing on disk, `logicalSize` bytes long.
    public func addDatalessFile(_ path: String, logicalSize: Int64) {
        add(path, .file(size: 0, modifiedAt: nil))
        state.withLock { $0.logicalSizes[PathMath.path(of: URL(filePath: path))] = logicalSize }
    }

    public func addFileData(_ path: String, _ data: Data) {
        add(path, .fileData(data))
    }

    public func addDirectory(_ path: String) {
        add(path, .directory)
    }

    public func addUnreadableDirectory(_ path: String) {
        add(path, .unreadableDirectory)
    }

    public func addSymbolicLink(_ path: String) {
        add(path, .symbolicLink)
    }

    /// A file with a second name, which `shred` must leave alone (test setup).
    public func addHardLinkedFile(_ path: String, size: Int64) {
        addFile(path, size: size)
        _ = state.withLock { $0.hardLinked.insert(PathMath.normalized(path)) }
    }

    /// A file far larger than the disk space it takes (test setup).
    public func addSparseFile(_ path: String, size: Int64) {
        addFile(path, size: size)
        _ = state.withLock { $0.sparse.insert(PathMath.normalized(path)) }
    }

    /// A folder where another disk is mounted (test setup).
    public func addVolume(_ path: String) {
        addDirectory(path)
        _ = state.withLock { $0.volumes.insert(PathMath.normalized(path)) }
    }

    // MARK: - FileSystemProviding

    public func attributes(of url: URL) throws -> FileAttributes {
        let path = PathMath.path(of: url)
        if state.withLock({ $0.volumes.contains(path) }) { return FileAttributes(kind: .directory, isVolume: true) }
        switch state.withLock({ $0.nodes[path] }) {
        case let .file(size, modifiedAt): let logicalSize = state.withLock { $0.logicalSizes[path] }
            return FileAttributes(
                kind: .file, size: size, modifiedAt: modifiedAt, logicalSize: logicalSize, freeable: freeableLimit(of: url)
            )
        case let .fileData(data): return FileAttributes(kind: .file, size: Int64(data.count))
        case .directory, .unreadableDirectory: return FileAttributes(kind: .directory)
        case .symbolicLink: return FileAttributes(kind: .symbolicLink)
        case nil: throw MacGlanzError.notFound(url)
        }
    }

    /// A stable identity for a path, so a test can build an item that matches what the store reports.
    public static func identity(forPath path: String) -> FileIdentity {
        var hash: UInt64 = 14_695_981_039_346_656_037
        for byte in PathMath.normalized(path).utf8 { hash = (hash ^ UInt64(byte)) &* 1_099_511_628_211 }
        return FileIdentity(device: 1, inode: hash)
    }

    /// Makes the path look like another file than the one scanned (test setup).
    public func setIdentity(_ path: String, _ identity: FileIdentity) {
        state.withLock { $0.identities[PathMath.normalized(path)] = identity }
    }

    /// Makes removing the path free only this much (test setup).
    public func setFreeableLimit(_ path: String, _ bytes: Int64) {
        state.withLock { $0.freeableLimits[PathMath.normalized(path)] = bytes }
    }

    public func freeableLimit(of url: URL) -> Int64? {
        let path = PathMath.path(of: url)
        return state.withLock { $0.freeableLimits[path] }
    }

    /// Makes the paths clones of one another (test setup).
    public func setClones(_ paths: [String], id: UInt64) {
        state.withLock { state in
            for path in paths { state.clones[PathMath.normalized(path)] = CloneIdentity(device: 1, id: id) }
        }
    }

    public func cloneIdentity(of url: URL) -> CloneIdentity? {
        let path = PathMath.path(of: url)
        return state.withLock { $0.clones[path] }
    }

    public func identity(of url: URL) throws -> FileIdentity? {
        let path = PathMath.path(of: url)
        let known = state.withLock { (exists: $0.nodes[path] != nil, set: $0.identities[path]) }
        guard known.exists else { throw MacGlanzError.notFound(url) }
        return known.set ?? Self.identity(forPath: path)
    }

    public func data(contentsOf url: URL) throws -> Data {
        switch state.withLock({ $0.nodes[PathMath.path(of: url)] }) {
        case let .fileData(data): return data
        case .file: throw CocoaError(.fileReadUnknown)
        case .directory, .unreadableDirectory, .symbolicLink: throw CocoaError(.fileReadUnknown)
        case nil: throw MacGlanzError.notFound(url)
        }
    }

    public func readChunks(of url: URL, size: Int, _ body: (Data) throws -> Void) throws {
        let data = try data(contentsOf: url)
        for start in stride(from: 0, to: data.count, by: size) {
            try body(data.subdata(in: start..<min(start + size, data.count)))
        }
    }

    public func contentsOfDirectory(at url: URL) throws -> [URL] {
        let path = PathMath.path(of: url)
        switch state.withLock({ $0.nodes[path] }) {
        case .directory: break
        case .unreadableDirectory: throw MacGlanzError.permissionDenied(url)
        case .file, .fileData, .symbolicLink: throw CocoaError(.fileReadUnknown)
        case nil: throw MacGlanzError.notFound(url)
        }
        return state.withLock { state in
            state.nodes.keys
                .filter { $0 != "/" && Self.parent(of: $0) == path }
                .sorted()
                .map { URL(filePath: $0, directoryHint: .inferFromPath) }
        }
    }

    // MARK: - FileStore

    public func exists(_ url: URL) -> Bool {
        state.withLock { $0.nodes[PathMath.path(of: url)] != nil }
    }

    public func createDirectory(at url: URL) throws {
        let path = PathMath.normalized(PathMath.path(of: url))
        state.withLock { state in
            var parent = Self.parent(of: path)
            while state.nodes[parent] == nil {
                state.nodes[parent] = .directory
                parent = Self.parent(of: parent)
            }
            state.nodes[path] = .directory
        }
    }

    public func createFileIfMissing(at url: URL) throws {
        let path = PathMath.normalized(PathMath.path(of: url))
        try state.withLock { state in
            if state.failWrites { throw CocoaError(.fileWriteUnknown) }
            guard state.nodes[path] == nil else { return }
            guard case .directory = state.nodes[Self.parent(of: path)] else {
                throw CocoaError(.fileWriteUnknown)
            }
            state.nodes[path] = .fileData(Data())
        }
    }

    public func write(_ data: Data, to url: URL) throws {
        let path = PathMath.normalized(PathMath.path(of: url))
        try state.withLock { state in
            if state.failWrites { throw CocoaError(.fileWriteUnknown) }
            var parent = Self.parent(of: path)
            while state.nodes[parent] == nil {
                state.nodes[parent] = .directory
                parent = Self.parent(of: parent)
            }
            guard case .directory = state.nodes[Self.parent(of: path)] else {
                throw CocoaError(.fileWriteUnknown)
            }
            state.nodes[path] = .fileData(data)
            state.written.append((url, data))
        }
    }

    public func append(_ data: Data, to url: URL) throws {
        let path = PathMath.normalized(PathMath.path(of: url))
        try state.withLock { state in
            if state.failWrites { throw CocoaError(.fileWriteUnknown) }
            var parent = Self.parent(of: path)
            while state.nodes[parent] == nil {
                state.nodes[parent] = .directory
                parent = Self.parent(of: parent)
            }
            if state.nodes[path] == nil {
                guard case .directory = state.nodes[Self.parent(of: path)] else {
                    throw CocoaError(.fileWriteUnknown)
                }
                state.nodes[path] = .fileData(Data())
            }
            guard case let .fileData(existing) = state.nodes[path] else {
                throw CocoaError(.fileWriteUnknown)
            }
            state.nodes[path] = .fileData(existing + data)
            state.appended.append((url, data))
        }
    }

    public func removeItem(at url: URL) throws {
        let path = PathMath.normalized(PathMath.path(of: url))
        state.withLock { state in
            guard state.nodes[path] != nil else { return }
            state.nodes = state.nodes.filter { !PathMath.isSameOrDescendant($0.key, of: path) }
            state.removed.append(url)
        }
    }

    public func moveItem(at source: URL, to destination: URL) throws {
        let from = PathMath.normalized(PathMath.path(of: source))
        let target = PathMath.normalized(PathMath.path(of: destination))
        try state.withLock { state in
            guard let node = state.nodes[from] else { throw MacGlanzError.notFound(source) }
            guard case .directory = state.nodes[Self.parent(of: target)] else { throw CocoaError(.fileWriteUnknown) }
            state.nodes[from] = nil
            state.nodes[target] = node
            state.moved.append((source, destination))
        }
    }

    public func trashItem(at path: URL) throws -> URL {
        let from = PathMath.normalized(PathMath.path(of: path))
        return try state.withLock { state in
            guard let node = state.nodes[from] else { throw MacGlanzError.notFound(path) }
            let trash = "/.Trash/" + URL(filePath: from).lastPathComponent
            state.nodes[from] = nil
            state.nodes[trash] = node
            state.trashed.append(path)
            return URL(filePath: trash, directoryHint: .inferFromPath)
        }
    }

    /// The real store's refusals in the same order (SPEC-024 REQ-SOL-03); nothing is overwritten,
    /// the call is recorded.
    public func shred(at url: URL, passes: Int, isAllowed: (URL) -> Bool) throws {
        let path = PathMath.normalized(PathMath.path(of: url))
        let attributes = try attributes(of: url)
        guard attributes.kind == .file else { throw MacGlanzError.notRegularFile(url) }
        let flags = state.withLock { (linked: $0.hardLinked.contains(path), sparse: $0.sparse.contains(path)) }
        guard !flags.linked else { throw MacGlanzError.hardLinked(url) }
        guard !flags.sparse else { throw MacGlanzError.sparseFile(url) }
        guard isAllowed(url) else { throw MacGlanzError.protectedPath(url) }
        state.withLock { $0.overwritten.append(OverwriteCall(url: url, size: attributes.size, passes: passes)) }
        try removeItem(at: url)
    }

    /// One process only: nobody else can hold the lock.
    public func withExclusiveAccess<Value>(to url: URL, _ body: () throws -> Value) throws -> Value {
        try body()
    }

    // MARK: - Private

    private func add(_ path: String, _ node: Node) {
        let path = PathMath.normalized(path)
        state.withLock { state in
            var parent = Self.parent(of: path)
            while state.nodes[parent] == nil {
                state.nodes[parent] = .directory
                parent = Self.parent(of: parent)
            }
            state.nodes[path] = node
        }
    }

    private static func parent(of path: String) -> String {
        guard let slash = path.lastIndex(of: "/"), slash != path.startIndex else { return "/" }
        return String(path[..<slash])
    }
}
