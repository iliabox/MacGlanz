#!/usr/bin/env bash
# Copyright (c) 2026 Ilia Bulychov
# SPDX-License-Identifier: GPL-3.0-only
#
# Packages MacGlanz.app locally, exactly like .github/workflows/release.yml does:
# builds the release binary, creates the .app bundle with an Info.plist that points
# the system Help menu at the bundled help book (macos/Help/MacGlanz.help), and zips it.
#
# Usage: bash scripts/package-app.sh [--mas] [version]   (default version: local)
#   --mas  build the Mac App Store flavor (-DMAS): reduced feature set, labeled in the UI,
#          bundle id dev.aistra.macglanz.mas, sandboxed.
# The direct download carries LICENSE and NOTICE; the App Store flavor does not (separate terms).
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
EXTRA_SWIFTC_FLAGS=()
MAS_ENTITLEMENTS=()
if [ "${MAS}" = "1" ]; then
    APP_NAME="MacGlanz MAS"
    BUNDLE_ID="dev.aistra.macglanz.mas"
    EXTRA_SWIFTC_FLAGS=(-Xswiftc -DMAS -Xswiftc -DSANDBOX)
    MAS_ENTITLEMENTS=(--entitlements ../xcode/AppStore.entitlements)
fi
BUNDLE_DIR="${APP_NAME}.app"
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
add CFBundleVersion string "${BUNDLE_VERSION}"
add CFBundleShortVersionString string "${BUNDLE_VERSION}"
add CFBundlePackageType string APPL
add CFBundleExecutable string "${APP_NAME}"
add CFBundleInfoDictionaryVersion string 6.0
add LSMinimumSystemVersion string 26.0
add NSHighResolutionCapable bool true
add LSUIElement bool false
add CFBundleHelpBookFolder string MacGlanz.help
add CFBundleHelpBookName string "MacGlanz Help"
# Bundle icon: the system renders this in the Dock/Finder and derives the Dark/Tinted
# icon styles from it (macOS 26 Appearance → Icon & widget style). Generated from
# assets/branding/app-icon-light.svg by scripts/render-branding.mjs.
add CFBundleIconFile string AppIcon
cp AppIcon.icns "${CONTENTS}/Resources/AppIcon.icns"

cp ../xcode/PrivacyInfo.xcprivacy "${CONTENTS}/Resources/PrivacyInfo.xcprivacy"
cp -R ../rules "${CONTENTS}/Resources/rules"
cp -R Help/MacGlanz.help "${CONTENTS}/Resources/MacGlanz.help"

# Build the Help Viewer search indexes for every language of the help book (best effort;
# without them the book opens but search is empty).
if command -v hiutil >/dev/null; then
    for lproj in "${CONTENTS}/Resources/MacGlanz.help/Contents/Resources/"*.lproj; do
        (cd "${lproj}" && hiutil -Caf search.helpindex . && hiutil -Caf search.cshelpindex .) 2>/dev/null || true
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
if command -v codesign >/dev/null; then
    if [ -n "${DEVELOPER_ID:-}" ]; then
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
if [ "${HAS_PASSWORD_AUTH}" = "1" ] || [ "${HAS_KEY_AUTH}" = "1" ]; then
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
rm -f "${APP_NAME}-${VERSION}.zip"
zip -r "${APP_NAME}-${VERSION}.zip" "macos/${BUNDLE_DIR}"
if [ "${MAS}" = "0" ]; then
    scripts/check-release-licenses.sh "${APP_NAME}-${VERSION}.zip" "macos/${BUNDLE_DIR}/Contents/Resources"
fi
echo "Created ${APP_NAME}-${VERSION}.zip — unzip and run macos/${BUNDLE_DIR}"
