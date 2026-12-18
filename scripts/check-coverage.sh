#!/bin/bash
# Copyright (c) 2026 Ilia Bulychov
# SPDX-License-Identifier: GPL-3.0-only
# Line coverage over every test bundle. Run `swift test --enable-code-coverage` first.
#
# Usage: scripts/check-coverage.sh <minimum percent>
#
# The minimum and the LCOV report (macos/coverage-report) cover the app's internal code. The outer
# ring is left out: the SwiftUI views and the thin adapters that only call macOS, which unit tests
# replace with fakes. The figure with the outer ring is printed too.
# The report directory holds the LCOV data (coverage.lcov) and a per-file coverage table in
# Markdown (coverage-table.md); the CI artifact upload picks both up.
set -euo pipefail

THRESHOLD="${1:?usage: check-coverage.sh <minimum percent>}"
cd "$(dirname "$0")/../macos"

# Never part of the result: tests, test fakes and generated code.
NOT_APP_CODE='/Tests/|/TestingUtilities/|/\.build/|^\.build/'
# Adapters are listed by name, so a new file counts until someone decides otherwise. A file that
# also holds logic does not belong here: move the logic out or test it.
ADAPTERS='FileManagerFileStore|FileManagerFileSystem|FoundationProcessRunner'
ADAPTERS="${ADAPTERS}|ImageIOPixelReader|LaunchctlController|ProcSampler|SystemPowerState"
ADAPTERS="${ADAPTERS}|SecurityScopedBookmarks|SystemReadings|URLResourceFileFlags|WorkspaceRunningApps"
NOT_INTERNAL="${NOT_APP_CODE}|/MacGlanzUI/Views/|/MacGlanzSystem/(${ADAPTERS})\.swift$"

PROFDATA="$(swift test --show-codecov-path)"
PROFDATA="$(dirname "${PROFDATA}")/default.profdata"
if [ ! -f "${PROFDATA}" ]; then
    echo "::error::no coverage data: run 'swift test --enable-code-coverage' first"
    exit 1
fi

# llvm-cov reads only the first binary unless each of the others follows its own -object.
OBJECTS=()
for bundle in "$(swift build --show-bin-path)"/*.xctest; do
    OBJECTS+=(-object "${bundle}/Contents/MacOS/$(basename "${bundle}" .xctest)")
done

percent() {
    xcrun llvm-cov export -summary-only "${OBJECTS[@]}" -instr-profile="${PROFDATA}" \
        -ignore-filename-regex="$1" | jq -er '.data[0].totals.lines | select(.count > 0) | .percent'
}

xcrun llvm-cov report "${OBJECTS[@]}" -instr-profile="${PROFDATA}" -ignore-filename-regex="${NOT_INTERNAL}"
mkdir -p coverage-report
xcrun llvm-cov export "${OBJECTS[@]}" -instr-profile="${PROFDATA}" -format=lcov \
    -ignore-filename-regex="${NOT_INTERNAL}" > coverage-report/coverage.lcov

# Per-file coverage table (Markdown), derived from the LCOV data above.
# Paths in the LCOV are absolute; the table shows them relative to the macos directory.
# The script has already cd'ed into macos, so the current directory is the base.
BASE="$(pwd)"
awk -v base="${BASE}" '
BEGIN {
    print "# Test coverage table"
    print ""
    print "| File | Lines | Covered | Coverage |"
    print "| --- | --- | --- | --- |"
}
function relpath(p) {
    if (index(p, base "/") == 1) {
        return substr(p, length(base) + 2)
    }
    return p
}
/^SF:/ {
    file = relpath(substr($0, 4))
    total = 0
    covered = 0
}
/^LF:/ { total = substr($0, 4) + 0 }
/^LH:/ { covered = substr($0, 4) + 0 }
/^end_of_record/ {
    if (total > 0) {
        printf "| %s | %d | %d | %.2f%% |\n", file, total, covered, covered * 100 / total
        sum_total += total
        sum_covered += covered
    }
}
END {
    if (sum_total > 0) {
        printf "| **Total** | %d | %d | %.2f%% |\n", sum_total, sum_covered, sum_covered * 100 / sum_total
    }
}
' coverage-report/coverage.lcov > coverage-report/coverage-table.md

INTERNAL="$(percent "${NOT_INTERNAL}")"
ALL="$(percent "${NOT_APP_CODE}")"
LC_ALL=C printf 'Line coverage: %.2f%% of internal code (minimum %s%%), %.2f%% with views and adapters\n' \
    "${INTERNAL}" "${THRESHOLD}" "${ALL}"
if ! jq -en --argjson actual "${INTERNAL}" --argjson minimum "${THRESHOLD}" '$actual >= $minimum' > /dev/null; then
    echo "::error::line coverage is below ${THRESHOLD}%"
    exit 1
fi

# Print the per-file table in the CI log as well, next to the summary line.
cat coverage-report/coverage-table.md
