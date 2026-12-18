// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Darwin
import Foundation
import MacGlanzCore

/// The real read-write file store through `FileManager`. Infrastructure adapter:
/// it lives outside MacGlanzCore, which only defines the `FileStore` protocol.
public struct FileManagerFileStore: FileStore {
    private let fileSystem = FileManagerFileSystem()

    private let lockTimeout: TimeInterval

    /// `lockTimeout`: how long to wait for another process that is writing.
    public init(lockTimeout: TimeInterval = 2) {
        self.lockTimeout = lockTimeout
    }

    public func attributes(of url: URL) throws -> FileAttributes {
        try fileSystem.attributes(of: url)
    }

    public func contentsOfDirectory(at url: URL) throws -> [URL] {
        try fileSystem.contentsOfDirectory(at: url)
    }

    public func data(contentsOf url: URL) throws -> Data {
        try fileSystem.data(contentsOf: url)
    }

    public func identity(of url: URL) throws -> FileIdentity? {
        try fileSystem.identity(of: url)
    }

    public func readChunks(of url: URL, size: Int, _ body: (Data) throws -> Void) throws {
        try fileSystem.readChunks(of: url, size: size, body)
    }

    public func exists(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path(percentEncoded: false))
    }

    public func createDirectory(at url: URL) throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    public func createFileIfMissing(at url: URL) throws {
        guard !exists(url) else { return }
        guard FileManager.default.createFile(atPath: url.path(percentEncoded: false), contents: nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
    }

    public func write(_ data: Data, to url: URL) throws {
        try data.write(to: url, options: .atomic)
    }

    public func append(_ data: Data, to url: URL) throws {
        try createDirectory(at: url.deletingLastPathComponent())
        try createFileIfMissing(at: url)
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: data)
    }

    /// Locks the folder itself, so no lock file is left behind. macOS releases the lock when the
    /// process ends, even after a crash.
    public func withExclusiveAccess<Value>(to url: URL, _ body: () throws -> Value) throws -> Value {
        let folder = url.deletingLastPathComponent()
        try createDirectory(at: folder)
        let descriptor = open(folder.path(percentEncoded: false), O_RDONLY | O_CLOEXEC)
        guard descriptor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        defer { close(descriptor) }
        let deadline = ContinuousClock.now + .seconds(lockTimeout)
        while flock(descriptor, LOCK_EX | LOCK_NB) != 0 {
            let code = errno
            // Some network volumes have no locks: writing without one beats not writing at all.
            if code == ENOTSUP { break }
            guard code == EWOULDBLOCK || code == EINTR, ContinuousClock.now < deadline else {
                throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
            }
            usleep(2_000)
        }
        return try body()
    }

    public func removeItem(at url: URL) throws {
        try FileManager.default.removeItem(at: url)
    }

    public func moveItem(at source: URL, to destination: URL) throws {
        try FileManager.default.moveItem(at: source, to: destination)
    }

    public func trashItem(at path: URL) throws -> URL {
        var resulting: NSURL?
        try FileManager.default.trashItem(at: path, resultingItemURL: &resulting)
        guard let url = resulting as URL? else {
            throw CocoaError(.fileWriteUnknown)
        }
        return url
    }

    /// SPEC-022 REQ-SEC-05: opens the file once without following a link, checks what was really
    /// opened, overwrites its whole logical length through that descriptor, and removes the name
    /// only while it still leads to the same file.
    public func shred(at url: URL, passes: Int, isAllowed: (URL) -> Bool) throws {
        let path = url.path(percentEncoded: false)
        let descriptor = open(path, O_WRONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else { throw Self.shredOpenError(errno, url) }
        defer { close(descriptor) }
        var opened = stat()
        guard fstat(descriptor, &opened) == 0 else { throw MacGlanzError.notFound(url) }
        guard opened.st_mode & S_IFMT == S_IFREG else { throw MacGlanzError.notRegularFile(url) }
        guard opened.st_nlink == 1 else { throw MacGlanzError.hardLinked(url) }
        let logical = Int64(opened.st_size)
        let allocated = Int64(opened.st_blocks) * 512
        guard logical <= Self.sparseFloor || logical <= 4 * allocated else { throw MacGlanzError.sparseFile(url) }
        var realPath = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        guard fcntl(descriptor, F_GETPATH, &realPath) == 0 else { throw MacGlanzError.protectedPath(url) }
        let openedPath = realPath.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
        guard let text = String(bytes: openedPath, encoding: .utf8), isAllowed(URL(filePath: text)) else {
            throw MacGlanzError.protectedPath(url)
        }
        try Self.overwrite(descriptor, length: logical, passes: passes, url: url)
        var current = stat()
        guard lstat(path, &current) == 0, current.st_dev == opened.st_dev, current.st_ino == opened.st_ino else {
            throw MacGlanzError.changedSinceCheck(url)
        }
        guard unlink(path) == 0 else { throw Self.shredOpenError(errno, url) }
    }

    /// Below this size a file is never called sparse: a small file may use few blocks (inline data).
    private static let sparseFloor: Int64 = 1 << 20

    private static func shredOpenError(_ code: Int32, _ url: URL) -> any Error {
        switch code {
        case ELOOP: MacGlanzError.notRegularFile(url)
        case ENOENT: MacGlanzError.notFound(url)
        case EACCES, EPERM: MacGlanzError.permissionDenied(url)
        default: CocoaError(.fileWriteUnknown)
        }
    }

    private static func overwrite(_ descriptor: Int32, length: Int64, passes: Int, url: URL) throws {
        var buffer = [UInt8](repeating: 0, count: 1 << 20)
        for _ in 0..<max(passes, 1) {
            var offset: Int64 = 0
            while offset < length {
                let count = Int(min(Int64(buffer.count), length - offset))
                buffer.withUnsafeMutableBytes { arc4random_buf($0.baseAddress, count) }
                let written = buffer.withUnsafeBytes { pwrite(descriptor, $0.baseAddress, count, off_t(offset)) }
                guard written == count else { throw MacGlanzError.permissionDenied(url) }
                offset += Int64(count)
            }
            if fcntl(descriptor, F_FULLFSYNC) != 0 { fsync(descriptor) }
        }
    }

    public func overwriteWithRandomData(at url: URL, size: Int64, passes: Int) throws {
        let handle = try FileHandle(forWritingTo: url)
        do {
            var generator = SystemRandomNumberGenerator()
            for _ in 0..<max(passes, 1) {
                try handle.seek(toOffset: 0)
                var remaining = Int(size)
                while remaining > 0 {
                    let count = min(remaining, 1 << 20)
                    let words = (0..<(count + 7) / 8).map { _ in generator.next() }
                    let bytes = words.withUnsafeBytes { Data($0.prefix(count)) }
                    try handle.write(contentsOf: bytes)
                    remaining -= count
                }
                try handle.synchronize()
            }
            try handle.close()
        } catch {
            try? handle.close()
            throw error
        }
    }
}
