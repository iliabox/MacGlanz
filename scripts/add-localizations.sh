#!/bin/bash
# Copyright (c) 2026 Ilia Bulychov
# SPDX-License-Identifier: GPL-3.0-only
#
# Declares the app's languages in its Info.plist. macOS picks the language from this list, not from
# the String Catalog in the package's resource bundle: without it the app is always in English,
# whatever is chosen in Settings or in System Settings. xcode/App-Info.plist has the same list.
#
# Usage: scripts/add-localizations.sh <path to the app's Info.plist>
set -euo pipefail

PLIST="${1:?usage: add-localizations.sh <Info.plist>}"
add() { /usr/libexec/PlistBuddy -c "Add :$1 $2 $3" "${PLIST}"; }
add CFBundleDevelopmentRegion string en
/usr/libexec/PlistBuddy -c "Add :CFBundleLocalizations array" "${PLIST}"
for language in en uk pt-PT es fr de it; do add CFBundleLocalizations: string "${language}"; done
