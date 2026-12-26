// Copyright (c) 2026 Ilia Bulychov
// SPDX-License-Identifier: GPL-3.0-only

import MacGlanzCore
import XCTest
@testable import MacGlanzUI

/// The custom About panel's data (SPEC-012): name/version fallbacks and copyright.
final class AppMetadataTests: XCTestCase {
    func testThePrivacyPolicyLinkPointsAtThePolicy() {
        XCTAssertEqual(AppMetadata.privacyPolicyURL.lastPathComponent, "PRIVACY.md")
        XCTAssertEqual(AppMetadata.privacyPolicyURL.scheme, "https")
    }

    func testFallsBackToDefaultsWithoutInfoPlist() {
        let metadata = AppMetadata.metadata(plist: nil)

        XCTAssertEqual(metadata.name, "MacGlanz")
        XCTAssertEqual(metadata.version, AppConstants.version)
        XCTAssertNil(metadata.build)
        XCTAssertEqual(metadata.copyrightLine, "Copyright © 2026 Ilia Bulychov glanz@aistra.dev")
        XCTAssertEqual(metadata.repositoryURL, URL(string: "https://github.com/iliabox/MacGlanz")!)
        XCTAssertEqual(metadata.supportURL, AppMetadata.defaultSupportURL)
        XCTAssertEqual(metadata.licenseLine, "GPL-3.0-only")
    }

    func testReadsDisplayNameVersionAndBuild() {
        let metadata = AppMetadata.metadata(
            plist: AppInfoPlist(displayName: "MacGlanz", shortVersionString: "2.3", build: "45")
        )

        XCTAssertEqual(metadata.name, "MacGlanz")
        XCTAssertEqual(metadata.version, "2.3")
        XCTAssertEqual(metadata.build, "45")
    }

    func testVersionFallsBackToBuildNumber() {
        let metadata = AppMetadata.metadata(plist: AppInfoPlist(build: "45"))

        XCTAssertEqual(metadata.version, "45")
        XCTAssertEqual(metadata.build, "45")
    }

    /// SPEC-000 CON-09: the donation link is only in the regular edition; GitHub is in both.
    func testTheDonationLinkIsHiddenInTheAppStoreEdition() {
        let regular = AppMetadata.metadata(plist: nil, isMAS: false)
        let appStore = AppMetadata.metadata(plist: nil, isMAS: true)

        XCTAssertEqual(regular.supportURL, AppMetadata.defaultSupportURL)
        XCTAssertNil(appStore.supportURL)
        XCTAssertEqual(regular.repositoryURL, AppMetadata.defaultRepositoryURL)
        XCTAssertEqual(appStore.repositoryURL, AppMetadata.defaultRepositoryURL)
        XCTAssertEqual(regular.licenseLine, AppMetadata.defaultLicenseLine)
        XCTAssertNil(appStore.licenseLine)
        XCTAssertEqual(regular.name, "MacGlanz")
        XCTAssertEqual(appStore.name, "Glanz for Mac")
    }

    /// Info.plist lies in `Contents`, not among the resources.
    func testAPackagedAppReportsTheVersionOfItsInfoPlist() throws {
        let app = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).app", directoryHint: .isDirectory)
        let contents = app.appending(path: "Contents", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: app) }
        let plist = ["CFBundleShortVersionString": "9.8.7", "CFBundleVersion": "654", "CFBundlePackageType": "APPL"]
        try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            .write(to: contents.appending(path: "Info.plist"))

        let metadata = AppMetadata.ofRunningApp(try XCTUnwrap(Bundle(url: app)))

        XCTAssertEqual(metadata.version, "9.8.7")
        XCTAssertEqual(metadata.build, "654")
    }

    func testTheRunningAppReadsItsBundleAndKeepsTheDefaults() {
        let metadata = AppMetadata.ofRunningApp(Bundle(for: AppMetadataTests.self))

        XCTAssertFalse(metadata.name.isEmpty)
        XCTAssertFalse(metadata.version.isEmpty)
        XCTAssertEqual(metadata.repositoryURL, AppMetadata.defaultRepositoryURL)
        XCTAssertEqual(metadata.licenseLine, AppMetadata.defaultLicenseLine)
    }
}
