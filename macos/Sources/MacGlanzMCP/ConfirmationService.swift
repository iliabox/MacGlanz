// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import CryptoKit
import Foundation
import MacGlanzCore
import Synchronization

/// Issues and verifies the confirmation tokens of destructive MCP actions (SPEC-016 §5,
/// REQ-MCP-04/05). Stateless token: `nonce.HMAC(secret, actionHash|expiresAt|nonce)`; the secret
/// is generated at server start and kept in memory only, so a restart invalidates every token.
/// A token works once, for exactly the plan hash it was issued for, until it expires.
public final class ConfirmationService: Sendable {
    public enum PendingKind: String, Sendable {
        case clean
        case undo
    }

    /// What `issue` returns to the agent; the human code is NOT here — it goes to the user's screen.
    public struct Issued: Sendable {
        public let token: String
        public let expiresAt: Date
    }

    /// A pending destructive action, kept in memory.
    public struct Pending: Sendable {
        public let kind: PendingKind
        public let actionHash: String
        public let code: String
        public let token: String
        public let issuedAt: Date
        public let expiresAt: Date
        /// For `clean`: the exact planned items, so the plan cannot be swapped before `clean`.
        public let items: [ScanItem]?
        /// For `undo`: the operation to put back.
        public let operationID: UUID?
    }

    /// 32 unambiguous characters: no 0/O/1/I/L, so a code read off a screen cannot be misread.
    private static let codeAlphabet = Array("ABCDEFGHJKMNPQRSTUVWXYZ23456789")

    private struct State {
        var pending: [String: Pending] = [:]
        var usedNonces: Set<String> = []
    }

    private let secret: SymmetricKey
    private let clock: any Clock
    private let ttlSeconds: TimeInterval
    private let state: Mutex<State>

    public init(
        secret: SymmetricKey = SymmetricKey(size: .bits256),
        clock: any Clock = SystemClock(),
        ttl: Duration = .seconds(600)
    ) {
        self.secret = secret
        self.clock = clock
        self.ttlSeconds = TimeInterval(ttl.components.seconds)
        state = Mutex(State())
    }

    /// Issues a token + human code for one action. `actionHash` binds the token to the exact plan
    /// (SHA-256 of the sorted item list, or the operation id for undo).
    public func issue(kind: PendingKind, actionHash: String, items: [ScanItem]? = nil, operationID: UUID? = nil) -> Issued {
        let nonce = UUID().uuidString
        let issuedAt = clock.now()
        let expiresAt = issuedAt.addingTimeInterval(ttlSeconds)
        let token = Self.makeToken(secret: secret, actionHash: actionHash, expiresAt: expiresAt, nonce: nonce)
        let code = Self.makeCode()
        let pending = Pending(
            kind: kind, actionHash: actionHash, code: code, token: token,
            issuedAt: issuedAt, expiresAt: expiresAt, items: items, operationID: operationID
        )
        state.withLock { state in
            // Expired pendings are dropped, so a long-running server does not accumulate them.
            state.pending = state.pending.filter { $0.value.expiresAt > clock.now() }
            state.pending[token] = pending
        }
        return Issued(token: token, expiresAt: expiresAt)
    }

    /// The pending action behind a token, when it exists and has not expired.
    public func pending(for token: String) -> Pending? {
        guard let pending = state.withLock({ $0.pending[token] }) else { return nil }
        guard pending.expiresAt > clock.now() else { return nil }
        return pending
    }

    /// Verifies token + action hash + human code and consumes the token (single-use).
    /// A cancelled code (the user pressed Cancel in the UI or ran `macglanz-cli cancel`) fails too.
    public func verifyAndConsume(token: String, actionHash: String, humanCode: String, cancelled: Bool) -> Bool {
        state.withLock { state in
            guard let pending = state.pending[token],
                  pending.actionHash == actionHash,
                  pending.code == humanCode,
                  pending.expiresAt > clock.now(),
                  !cancelled,
                  state.usedNonces.insert(Self.nonce(of: token)).inserted
            else { return false }
            state.pending[token] = nil
            return true
        }
    }

    /// Drops the pending action with this human code (Cancel in the UI / `macglanz-cli cancel <code>`).
    public func cancel(code: String) {
        state.withLock { state in
            if let token = state.pending.first(where: { $0.value.code == code })?.key {
                state.pending[token] = nil
            }
        }
    }

    /// SHA-256 hex of the sorted "path|size" lines — the plan hash a token is bound to.
    public static func planHash(of items: [ScanItem]) -> String {
        let lines = items
            .map { "\(PathMath.path(of: $0.path))|\($0.size)" }
            .sorted()
            .joined(separator: "\n")
        return SHA256.hash(data: Data(lines.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private static func makeToken(secret: SymmetricKey, actionHash: String, expiresAt: Date, nonce: String) -> String {
        let payload = Data("\(actionHash)|\(expiresAt.timeIntervalSince1970)|\(nonce)".utf8)
        let mac = HMAC<SHA256>.authenticationCode(for: payload, using: secret)
        return "\(nonce).\(mac.map { String(format: "%02x", $0) }.joined())"
    }

    private static func nonce(of token: String) -> String {
        String(token.prefix(while: { $0 != "." }))
    }

    private static func makeCode() -> String {
        let code = (0..<4).map { _ in codeAlphabet.randomElement() ?? "A" }
        return "GLZ-\(String(code))"
    }
}
