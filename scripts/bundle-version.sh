#!/usr/bin/env bash
# Copyright (c) 2026 Ilia Bulychov
# SPDX-License-Identifier: GPL-3.0-only
#
# Prints the version for Info.plist from a release tag: v1.2.3 and v1.2.3-beta.1 both give 1.2.3.
# macOS and the App Store take only numbers there, one to three of them, separated by dots.
#
# Usage: bash scripts/bundle-version.sh <tag>
set -euo pipefail

number="${1#v}"
number="${number%%-*}"
if ! [[ "${number}" =~ ^[0-9]+(\.[0-9]+){0,2}$ ]]; then
    echo "'$1' is not a version: use a tag like v1.2.3" >&2
    exit 1
fi
echo "${number}"
