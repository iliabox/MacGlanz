#!/usr/bin/env bash
# Copyright (c) 2026 Ilia Bulychov
# SPDX-License-Identifier: GPL-3.0-only
#
# Fails unless a release archive of a direct download carries LICENSE and NOTICE, unchanged.
# Not for the App Store edition: it is not distributed under these terms.
#
# Usage: scripts/check-release-licenses.sh <zip> <folder inside the zip>
set -euo pipefail
ZIP="${1:?usage: check-release-licenses.sh <zip> <folder inside the zip>}"
FOLDER="${2:?usage: check-release-licenses.sh <zip> <folder inside the zip>}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"

status=0
for name in LICENSE NOTICE; do
    if ! unzip -p "${ZIP}" "${FOLDER}/${name}" 2>/dev/null | cmp -s - "${ROOT}/${name}"; then
        echo "::error::${ZIP} has no ${FOLDER}/${name}, or it differs from the repository's ${name}"
        status=1
    fi
done

[ "${status}" -eq 0 ] && echo "Release licenses: OK (${ZIP})"
exit "${status}"
