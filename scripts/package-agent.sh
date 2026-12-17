#!/bin/bash
# Copyright (c) 2026 Ilia Bulychov
# SPDX-License-Identifier: GPL-3.0-only
#
# Puts the menu bar agent into a packaged MacGlanz.app (SPEC-010): the agent as an app of its own
# and the launchd job that SMAppService registers when the user turns the agent on in Settings.
# Run it after `swift build -c release --product MacGlanzAgent` and before signing the app.
#
# Usage: scripts/package-agent.sh <path to MacGlanz.app> <version>
set -euo pipefail

APP="${1:?usage: package-agent.sh <app> <version>}"
VERSION="${2:?usage: package-agent.sh <app> <version>}"
BUILD="$(cd "$(dirname "$0")/../macos" && pwd)/.build/release"

# `AppAgentServiceNameProvider` in MacGlanzCore: bundle id, launchd label and mach service in one.
ID="dev.aistra.macglanz.agent"
AGENT="Contents/Library/LoginItems/MacGlanzAgent.app"
JOB="${APP}/Contents/Library/LaunchAgents/${ID}.plist"

rm -rf "${APP:?}/${AGENT}"
mkdir -p "${APP}/${AGENT}/Contents/MacOS" "${APP}/${AGENT}/Contents/Resources" "$(dirname "${JOB}")"
cp "${BUILD}/MacGlanzAgent" "${APP}/${AGENT}/Contents/MacOS/MacGlanzAgent"
cp -R "${BUILD}/MacGlanz_MacGlanzAgent.bundle" "${APP}/${AGENT}/Contents/Resources/"

cat > "${APP}/${AGENT}/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>MacGlanz Agent</string>
    <key>CFBundleDisplayName</key><string>MacGlanz Agent</string>
    <key>CFBundleIdentifier</key><string>${ID}</string>
    <key>CFBundleExecutable</key><string>MacGlanzAgent</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
    <key>CFBundleVersion</key><string>${VERSION}</string>
    <key>CFBundleShortVersionString</key><string>${VERSION}</string>
    <key>LSMinimumSystemVersion</key><string>26.0</string>
    <key>LSUIElement</key><true/>
</dict>
</plist>
PLIST

# No KeepAlive: after Quit Agent it stays closed until the next login.
cat > "${JOB}" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key><string>${ID}</string>
    <key>BundleProgram</key><string>${AGENT}/Contents/MacOS/MacGlanzAgent</string>
    <key>MachServices</key>
    <dict>
        <key>${ID}</key><true/>
    </dict>
    <key>RunAtLoad</key><true/>
    <key>LimitLoadToSessionType</key><string>Aqua</string>
</dict>
</plist>
PLIST
plutil -lint -s "${APP}/${AGENT}/Contents/Info.plist" "${JOB}"
