// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import MacGlanzCore
import Security
import XCTest

@testable import MacGlanzSystem

/// SPEC-022 REQ-SEC-09: only MacGlanz's own app and agent, from one team, may use the XPC channel.
final class XPCPeerRequirementTests: XCTestCase {
    func testAlert12_TheRequirementNamesTheTeamAndBothPrograms() {
        let text = XPCPeerRequirement.requirement(teamID: "ABCDE12345")

        XCTAssertTrue(text.contains("anchor apple generic"))
        XCTAssertTrue(text.contains("certificate leaf[subject.OU] = \"ABCDE12345\""))
        XCTAssertTrue(text.contains("identifier \"\(AppConstants.bundleID)\""))
        XCTAssertTrue(text.contains("identifier \"\(AppConstants.agentBundleID)\""))
    }

    func testWithoutATeamOnlyTheIdentifiersAreChecked() {
        let text = XPCPeerRequirement.requirement(teamID: nil)

        XCTAssertFalse(text.contains("anchor"))
        XCTAssertTrue(text.contains("identifier \"\(AppConstants.agentBundleID)\""))
        XCTAssertEqual(XPCPeerRequirement.requirement(teamID: ""), text)
    }

    func testEveryRequirementIsValidCodeSigningSyntax() {
        for team in [nil, "ABCDE12345"] {
            var requirement: SecRequirement?
            let status = SecRequirementCreateWithString(
                XPCPeerRequirement.requirement(teamID: team) as CFString, [], &requirement
            )
            XCTAssertEqual(status, errSecSuccess)
        }
    }

    func testTheCurrentRequirementIsValidForThisProcess() {
        var requirement: SecRequirement?
        let status = SecRequirementCreateWithString(XPCPeerRequirement.current() as CFString, [], &requirement)
        XCTAssertEqual(status, errSecSuccess)
    }
}
