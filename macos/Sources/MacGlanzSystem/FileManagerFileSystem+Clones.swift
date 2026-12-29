// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Darwin
import Foundation
import MacGlanzCore

/// What APFS says files share, through `getattrlist` (SPEC-006 REQ-DUP-07, REQ-DUP-08).
extension FileManagerFileSystem {
    /// Zero for a name of a file that has other names, and for a file that is gone or cannot be
    /// asked. For a file that may share blocks, its private size: what is in no clone and no
    /// snapshot. Nil, the whole size, for every other file and where the volume knows no clones.
    public func freeableLimit(of url: URL) -> Int64? {
        let path = url.path(percentEncoded: false)
        var info = stat()
        guard lstat(path, &info) == 0, info.st_nlink == 1, let found = CloneAttributes(path: path) else { return 0 }
        guard let flags = found.flags, flags & UInt64(EF_MAY_SHARE_BLOCKS) != 0 else { return nil }
        return found.privateSize ?? 0
    }

    /// The clone ID, for a file that shares all its blocks. It is read after `fsync`: bytes
    /// written through a memory mapping change the ID only once they are flushed, and until then
    /// two different files still have the same one. Nothing is said of compressed files, whose
    /// content is not in the data the ID stands for.
    public func cloneIdentity(of url: URL) -> CloneIdentity? {
        let path = url.path(percentEncoded: false)
        // Asked first without opening, so that only clones are flushed.
        guard Self.cloneIdentity(path: path) != nil else { return nil }
        let descriptor = open(path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        guard descriptor >= 0 else { return nil }
        defer { close(descriptor) }
        guard fsync(descriptor) == 0 else { return nil }
        return Self.cloneIdentity(path: path)
    }

    private static func cloneIdentity(path: String) -> CloneIdentity? {
        var info = stat()
        guard lstat(path, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_flags & UInt32(UF_COMPRESSED) == 0,
              let found = CloneAttributes(path: path), let flags = found.flags,
              flags & UInt64(EF_SHARES_ALL_BLOCKS) != 0, let id = found.cloneID, id != 0 else { return nil }
        return CloneIdentity(device: Int64(info.st_dev), id: id)
    }
}

/// The clone attributes of one path; each is nil when the volume did not give it.
private struct CloneAttributes {
    var privateSize: Int64?
    var cloneID: UInt64?
    var flags: UInt64?

    init?(path: String) {
        var request = attrlist()
        request.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
        request.commonattr = attrgroup_t(ATTR_CMN_RETURNED_ATTRS)
        request.forkattr = attrgroup_t(ATTR_CMNEXT_PRIVATESIZE | ATTR_CMNEXT_CLONEID | ATTR_CMNEXT_EXT_FLAGS)
        // The length, the set of attributes returned, then three 8-byte values at most.
        var buffer = [UInt8](repeating: 0, count: 64)
        let options = UInt32(FSOPT_ATTR_CMN_EXTENDED | FSOPT_NOFOLLOW)
        let status = buffer.withUnsafeMutableBytes { getattrlist(path, &request, $0.baseAddress, $0.count, options) }
        guard status == 0 else { return nil }
        buffer.withUnsafeBytes { bytes in
            var offset = MemoryLayout<UInt32>.size
            let returned = bytes.loadUnaligned(fromByteOffset: offset, as: attribute_set_t.self).forkattr
            offset += MemoryLayout<attribute_set_t>.size
            // Values come in the order of their bits.
            func next(_ attribute: Int32) -> UInt64? {
                guard returned & attrgroup_t(attribute) != 0 else { return nil }
                defer { offset += MemoryLayout<UInt64>.size }
                return bytes.loadUnaligned(fromByteOffset: offset, as: UInt64.self)
            }
            privateSize = next(ATTR_CMNEXT_PRIVATESIZE).map { Int64(bitPattern: $0) }
            cloneID = next(ATTR_CMNEXT_CLONEID)
            flags = next(ATTR_CMNEXT_EXT_FLAGS)
        }
    }
}
