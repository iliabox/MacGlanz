// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import MacGlanzCore
import XCTest

/// SPEC-010 REQ-MBA-04: the agent's XPC mach service name is provided by a DI seam;
/// the default derives it from the bundle id.
final class AgentServiceNameProviderTests: XCTestCase {
    func testTheDefaultProviderDerivesTheServiceNameFromTheBundleID() {
        XCTAssertEqual(AppAgentServiceNameProvider().serviceName, "dev.aistra.macglanz.agent")
    }

    func testTheProviderCarriesACustomServiceName() {
        XCTAssertEqual(AppAgentServiceNameProvider(serviceName: "com.example.agent").serviceName, "com.example.agent")
    }
}
