// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import Security
import Synchronization

/// Who may talk to the menu bar agent's XPC listeners (SPEC-022 REQ-SEC-09): only MacGlanz's own
/// app, agent and MCP server, signed by the same team as the process that checks. The requirement is built from
/// this process's own signature, so a release build needs no team id written into the code.
public enum XPCPeerRequirement {
    /// The programs that talk to each other over XPC.
    public static let allowedIdentifiers = [AppConstants.bundleID, AppConstants.agentBundleID, AppConstants.mcpBundleID]

    private static let warned = Mutex(false)

    /// The code-signing requirement string for a peer. With a team id the peer must also be signed
    /// by that team; without one (an ad-hoc contributor build) only its identifier is checked.
    public static func requirement(teamID: String?, identifiers: [String] = allowedIdentifiers) -> String {
        let named = identifiers.map { "identifier \"\($0)\"" }.joined(separator: " or ")
        guard let teamID, !teamID.isEmpty else { return named }
        return "anchor apple generic and certificate leaf[subject.OU] = \"\(teamID)\" and (\(named))"
    }

    /// The requirement for this process's own team. Logs once when the build has no team id.
    public static func current(identifiers: [String] = allowedIdentifiers) -> String {
        let team = ownTeamID()
        if team == nil, warned.withLock({ let first = !$0; $0 = true; return first }) {
            NSLog("MacGlanz: this build has no team id; the XPC peer is checked by its identifier only.")
        }
        return requirement(teamID: team, identifiers: identifiers)
    }

    private static func ownTeamID() -> String? {
        var code: SecCode?
        var staticCode: SecStaticCode?
        var info: CFDictionary?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code,
              SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode,
              SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let values = info as? [String: Any]
        else { return nil }
        return values[kSecCodeInfoTeamIdentifier as String] as? String
    }
}
