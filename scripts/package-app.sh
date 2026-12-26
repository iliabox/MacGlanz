#!/usr/bin/env bash
# Copyright (c) 2026 Ilia Bulychov
# SPDX-License-Identifier: GPL-3.0-only
#
# Packages MacGlanz.app locally, exactly like .github/workflows/release.yml does:
# builds the release binary, creates the .app bundle with an Info.plist that points
# the system Help menu at the bundled help book (macos/Help/MacGlanz.help), and zips it.
#
# Usage: bash scripts/package-app.sh [--mas] [version]   (default version: local)
#   --mas  build the Mac App Store flavor (-DMAS): app name "Glanz for Mac", fewer screens,
#          bundle id dev.aistra.macglanz.mas, sandboxed.
# The direct download carries LICENSE and NOTICE; the App Store flavor does not (Apple's Standard EULA).
#
# App Store upload package (--mas): set all three, and the script also makes "macos/mas/Glanz for Mac.pkg"
# for Transporter; with none of them the app is signed ad hoc, for local testing only.
#   APP_STORE_IDENTITY="Apple Distribution: <name> (<TEAMID>)"
#   INSTALLER_IDENTITY="3rd Party Mac Developer Installer: <name> (<TEAMID>)"
#   PROVISIONING_PROFILE=<path to the "Mac App Store Connect" profile of dev.aistra.macglanz.mas>
#   BUILD_NUMBER=<n>   optional CFBundleVersion: every upload of one version needs a higher one
# Output: MacGlanz-<version>.zip (or MacGlanz-MAS-<version>.zip with --mas) at the repo root.
# Run the .app from there — `swift run` is a bare binary and the system Help book only works
# from the bundle.
#
# Signing / notarization (direct download): driven only by environment variables,
# so no credentials ever enter the repo (CON-06):
#   DEVELOPER_ID="Developer ID Application: <TEAMID>"   codesign with hardened runtime
#   APPLE_ID / TEAM_ID / NOTARY_PASSWORD (or APP_STORE_CONNECT_KEY+KEY_ID+ISSUER)
#                                                         notarytool submit + staple
# Without them the script falls back to an ad-hoc signature (local testing only).
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
cd macos

MAS=0
VERSION="local"
for arg in "$@"; do
    case "$arg" in
        --mas) MAS=1 ;;
        *) VERSION="$arg" ;;
    esac
done

# Info.plist takes only numbers; the zip keeps the version as given.
# A local build carries the version of the code (AppConstants.swift), so it matches the release.
BUNDLE_VERSION="$(sed -n 's/.*static let version = "\(.*\)".*/\1/p' ../macos/Sources/MacGlanzCore/Models/AppConstants.swift 2>/dev/null || true)"
[ -n "${BUNDLE_VERSION}" ] || BUNDLE_VERSION="0.0.0"
if [ "${VERSION}" != "local" ]; then BUNDLE_VERSION="$(bash ../scripts/bundle-version.sh "${VERSION}")"; fi

APP_NAME="MacGlanz"
BUNDLE_ID="dev.aistra.macglanz"
HELP_BOOK="MacGlanz"
EXTRA_SWIFTC_FLAGS=()
MAS_ENTITLEMENTS=()
ZIP_PREFIX="MacGlanz"
UPLOAD=0
BUILD_VERSION="${BUNDLE_VERSION}"
if [ "${MAS}" = "1" ]; then
    ZIP_PREFIX="MacGlanz-MAS"
    BUILD_VERSION="${BUILD_NUMBER:-${BUNDLE_VERSION}}"
    # Checked before the long build: an upload package needs all three
    SET=0
    for name in APP_STORE_IDENTITY INSTALLER_IDENTITY PROVISIONING_PROFILE; do
        if [ -n "${!name:-}" ]; then SET=$((SET + 1)); fi
    done
    if [ "${SET}" = "3" ]; then
        UPLOAD=1
        [ -f "${PROVISIONING_PROFILE}" ] || { echo "error: no provisioning profile at ${PROVISIONING_PROFILE} (give an absolute path)" >&2; exit 1; }
    elif [ "${SET}" != "0" ]; then
        echo "error: set APP_STORE_IDENTITY, INSTALLER_IDENTITY and PROVISIONING_PROFILE, or none of them" >&2
        exit 1
    fi
    BUNDLE_ID="dev.aistra.macglanz.mas"
    APP_NAME="Glanz for Mac"
    HELP_BOOK="GlanzForMac"
    EXTRA_SWIFTC_FLAGS=(-Xswiftc -DMAS -Xswiftc -DSANDBOX)
    MAS_ENTITLEMENTS=(--entitlements ../xcode/AppStore.entitlements)
fi
BUNDLE_DIR="${APP_NAME}.app"
# Its own folder: the file name is the same as the direct download's
if [ "${MAS}" = "1" ]; then BUNDLE_DIR="mas/${APP_NAME}.app"; fi
CONTENTS="${BUNDLE_DIR}/Contents"

# bash 3.2 (macOS /bin/bash) + set -u: expanding an empty array errors as "unbound variable",
# so guard the expansion.
swift build -c release --product MacGlanz ${EXTRA_SWIFTC_FLAGS[@]+"${EXTRA_SWIFTC_FLAGS[@]}"}

rm -rf "${BUNDLE_DIR}"
mkdir -p "${CONTENTS}/MacOS" "${CONTENTS}/Resources"
cp .build/release/MacGlanz "${CONTENTS}/MacOS/${APP_NAME}"

PLIST="${CONTENTS}/Info.plist"
# No touch: PlistBuddy creates the plist on the first Add; an existing empty file would fail to parse.
add() { /usr/libexec/PlistBuddy -c "Add :$1 $2 $3" "${PLIST}"; }
add CFBundleName string "${APP_NAME}"
add CFBundleDisplayName string "${APP_NAME}"
add CFBundleIdentifier string "${BUNDLE_ID}"
add CFBundleVersion string "${BUILD_VERSION}"
add CFBundleShortVersionString string "${BUNDLE_VERSION}"
add CFBundlePackageType string APPL
add CFBundleExecutable string "${APP_NAME}"
add CFBundleInfoDictionaryVersion string 6.0
add LSMinimumSystemVersion string 26.0
add NSHighResolutionCapable bool true
add LSUIElement bool false
add CFBundleHelpBookFolder string "${HELP_BOOK}.help"
add CFBundleHelpBookName string "${APP_NAME} Help"
# Bundle icon: the system renders this in the Dock/Finder and derives the Dark/Tinted
# icon styles from it (macOS 26 Appearance → Icon & widget style). Generated from
# assets/branding/app-icon-light.svg by scripts/render-branding.mjs.
add CFBundleIconFile string AppIcon
cp AppIcon.icns "${CONTENTS}/Resources/AppIcon.icns"

cp ../xcode/PrivacyInfo.xcprivacy "${CONTENTS}/Resources/PrivacyInfo.xcprivacy"
cp -R ../rules "${CONTENTS}/Resources/rules"
cp -R "Help/${HELP_BOOK}.help" "${CONTENTS}/Resources/${HELP_BOOK}.help"

# Build the Help Viewer search indexes for every language of the help book (best effort;
# without them the book opens but search is empty).
if command -v hiutil >/dev/null; then
    for lproj in "${CONTENTS}/Resources/${HELP_BOOK}.help/Contents/Resources/"*.lproj; do
        (cd "${lproj}" && hiutil -Caf search.helpindex . && hiutil -Caf search.cshelpindex .) 2>/dev/null || true
    done
fi
# What App Store Connect asks of an upload, on top of the keys above
if [ "${MAS}" = "1" ]; then
    add MacGlanzEdition string app-store
    add LSApplicationCategoryType string public.app-category.utilities
    add ITSAppUsesNonExemptEncryption bool false
    add NSHumanReadableCopyright string "Copyright © 2026 Ilia Bulychov"
    add CFBundleDevelopmentRegion string en
    /usr/libexec/PlistBuddy -c "Add :CFBundleLocalizations array" "${PLIST}"
    for language in en uk pt-PT es fr de it; do add CFBundleLocalizations: string "${language}"; done
    /usr/libexec/PlistBuddy -c "Add :CFBundleSupportedPlatforms array" "${PLIST}"
    add CFBundleSupportedPlatforms: string MacOSX
    # Which Xcode and SDK built it: Xcode writes these into every bundle it makes, so take them
    # from a resource bundle of this same build.
    TOOLCHAIN=".build/release/MacGlanz_MacGlanzUI.bundle/Contents/Info.plist"
    for key in BuildMachineOSBuild DTCompiler DTPlatformBuild DTPlatformName DTPlatformVersion \
        DTSDKBuild DTSDKName DTXcode DTXcodeBuild; do
        add "${key}" string "$(/usr/libexec/PlistBuddy -c "Print :${key}" "${TOOLCHAIN}")"
    done
fi

# SwiftPM resource bundles (rules copy, String Catalog) must sit next to the binary's
# bundle accessor — without them the app crashes at launch ("unable to find bundle").
for module in MacGlanzScan MacGlanzUI; do
    cp -R ".build/release/MacGlanz_${module}.bundle" "${CONTENTS}/Resources/"
done

# The GPL text goes with the direct download only, and before signing, which seals it.
# The menu bar agent is not in the Mac App Store flavor: there it would need a sandbox of its own.
if [ "${MAS}" = "0" ]; then
    cp ../LICENSE ../NOTICE "${CONTENTS}/Resources/"
    swift build -c release --product MacGlanzAgent
    ../scripts/package-agent.sh "${BUNDLE_DIR}" "${BUNDLE_VERSION}"
fi

# Signing: Developer ID with hardened runtime when DEVELOPER_ID is set,
# otherwise an ad-hoc signature (local testing only — Help Viewer refuses unsigned books).
if [ "${UPLOAD}" = "1" ]; then
    echo "Signing for the App Store…"
    cp "${PROVISIONING_PROFILE}" "${CONTENTS}/embedded.provisionprofile"
    # The two identifiers App Store Connect compares with the profile
    WORK="$(mktemp -d)"
    trap 'rm -rf "${WORK}"' EXIT
    security cms -D -i "${PROVISIONING_PROFILE}" > "${WORK}/profile.plist"
    cp ../xcode/AppStore.entitlements "${WORK}/entitlements.plist"
    for key in com.apple.application-identifier com.apple.developer.team-identifier; do
        value="$(/usr/libexec/PlistBuddy -c "Print :Entitlements:${key}" "${WORK}/profile.plist")"
        /usr/libexec/PlistBuddy -c "Add :${key} string ${value}" "${WORK}/entitlements.plist"
    done
    case "$(/usr/libexec/PlistBuddy -c "Print :com.apple.application-identifier" "${WORK}/entitlements.plist")" in
        *".${BUNDLE_ID}") ;;
        *) echo "error: the provisioning profile is not for ${BUNDLE_ID}" >&2; exit 1 ;;
    esac
    xattr -cr "${BUNDLE_DIR}"
    codesign --force --options runtime --timestamp --entitlements "${WORK}/entitlements.plist" \
        --sign "${APP_STORE_IDENTITY}" "${BUNDLE_DIR}"
    codesign --verify --strict --verbose=2 "${BUNDLE_DIR}"
    rm -f "mas/${APP_NAME}.pkg"
    productbuild --component "${BUNDLE_DIR}" /Applications --sign "${INSTALLER_IDENTITY}" "mas/${APP_NAME}.pkg"
    echo "Created macos/mas/${APP_NAME}.pkg — upload it with Transporter."
elif command -v codesign >/dev/null; then
    if [ "${MAS}" = "0" ] && [ -n "${DEVELOPER_ID:-}" ]; then
        echo "Signing with Developer ID (hardened runtime)…"
        # --deep signs the agent inside as well
        codesign --force --deep --options runtime ${MAS_ENTITLEMENTS[@]+"${MAS_ENTITLEMENTS[@]}"} --sign "${DEVELOPER_ID}" "${BUNDLE_DIR}"
    else
        echo "DEVELOPER_ID not set — ad-hoc signature (local only)."
        codesign --force --deep --sign - ${MAS_ENTITLEMENTS[@]+"${MAS_ENTITLEMENTS[@]}"} "${BUNDLE_DIR}"
    fi
fi

# Notarization: only when the Apple credentials are in the environment;
# never in the repo. Runs with an app-specific password (APPLE_ID+TEAM_ID+NOTARY_PASSWORD)
# or with an App Store Connect API key (APP_STORE_CONNECT_KEY+KEY_ID+ISSUER).
# Submits the zip, waits, and staples the ticket to the .app.
HAS_PASSWORD_AUTH=0
[ -n "${APPLE_ID:-}" ] && [ -n "${TEAM_ID:-}" ] && [ -n "${NOTARY_PASSWORD:-}" ] && HAS_PASSWORD_AUTH=1
HAS_KEY_AUTH=0
[ -n "${APP_STORE_CONNECT_KEY:-}" ] && [ -n "${APP_STORE_CONNECT_KEY_ID:-}" ] && [ -n "${APP_STORE_CONNECT_ISSUER:-}" ] && HAS_KEY_AUTH=1
if [ "${MAS}" = "1" ]; then
    : # the App Store checks its uploads itself: no notarization
elif [ "${HAS_PASSWORD_AUTH}" = "1" ] || [ "${HAS_KEY_AUTH}" = "1" ]; then
    if xcrun --find notarytool >/dev/null 2>&1; then
        cd ..
        ZIP_NAME="${APP_NAME}-${VERSION}.zip"
        rm -f "${ZIP_NAME}"
        zip -r "${ZIP_NAME}" "macos/${BUNDLE_DIR}" >/dev/null
        cd macos
        if [ "${HAS_PASSWORD_AUTH}" = "1" ]; then
            xcrun notarytool submit "../${ZIP_NAME}" --apple-id "${APPLE_ID}" --team-id "${TEAM_ID}" \
                --password "${NOTARY_PASSWORD}" --wait
        else
            xcrun notarytool submit "../${ZIP_NAME}" \
                --key "${APP_STORE_CONNECT_KEY}" --key-id "${APP_STORE_CONNECT_KEY_ID}" \
                --issuer "${APP_STORE_CONNECT_ISSUER}" --wait
        fi
        xcrun stapler staple "${BUNDLE_DIR}"
        xcrun stapler validate "${BUNDLE_DIR}"
    else
        echo "WARNING: notarization credentials set but notarytool not found — install Xcode (xcrun --find notarytool)."
    fi
else
    echo "WARNING: notarization skipped — set NOTARY_PASSWORD+APPLE_ID+TEAM_ID or APP_STORE_CONNECT_KEY+KEY_ID+ISSUER."
fi

cd ..
rm -f "${ZIP_PREFIX}-${VERSION}.zip"
zip -r "${ZIP_PREFIX}-${VERSION}.zip" "macos/${BUNDLE_DIR}"
if [ "${MAS}" = "0" ]; then
    scripts/check-release-licenses.sh "${ZIP_PREFIX}-${VERSION}.zip" "macos/${BUNDLE_DIR}/Contents/Resources"
fi
echo "Created ${ZIP_PREFIX}-${VERSION}.zip — unzip and run macos/${BUNDLE_DIR}"
