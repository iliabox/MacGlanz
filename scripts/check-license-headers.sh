#!/usr/bin/env bash
# Copyright (c) 2026 Ilia Bulychov
# SPDX-License-Identifier: GPL-3.0-only
#
# Fails if a tracked source file lacks the copyright header required by the project (see NOTICE).
# The header must appear within the first 5 lines (Package.swift keeps `swift-tools-version` on line 1).
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"

status=0
while IFS= read -r -d '' file; do
    head_lines=$(head -n 5 "$file")
    if ! grep -q 'Copyright (c) 2026 Ilia Bulychov' <<<"$head_lines" \
        || ! grep -q 'SPDX-License-Identifier: GPL-3.0-only' <<<"$head_lines"; then
        echo "::error file=$file::missing copyright/SPDX header (see NOTICE)"
        status=1
    fi
done < <(git ls-files -z -- '*.swift' '*.sh' '*.py')

[ "$status" -eq 0 ] && echo "License headers: OK"
exit "$status"
