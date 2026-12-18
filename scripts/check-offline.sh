#!/usr/bin/env bash
# Copyright (c) 2026 Ilia Bulychov
# SPDX-License-Identifier: GPL-3.0-only
#
# MacGlanz works fully offline (SPEC-000 CON-06). Fails if app code uses the network, or if an
# entitlements file asks for network access. Local XPC with the menu bar agent is not network
# access and is not matched. Usage: check-offline.sh [repository root]
set -euo pipefail
ROOT="${1:-$(git rev-parse --show-toplevel)}"
cd "${ROOT}"

# APIs and frameworks that reach the network. Comment lines are skipped.
CODE='URLSession|URLRequest|NSURLConnection|NSURLSession|URLSessionConfiguration'
CODE="${CODE}|import Network|import CFNetwork|import WebKit|WKWebView|NWConnection|NWListener|NWPathMonitor"
CODE="${CODE}|CFHTTP|CFSocket|CFStream|CFReadStream|CFWriteStream|CFNetService|SCNetworkReachability"
CODE="${CODE}|getaddrinfo|gethostbyname|\\bsocket\\(|MultipeerConnectivity|GKSession|NSNetService|NetServiceBrowser"
CODE="${CODE}|Data\\(contentsOf: *URL\\(string|String\\(contentsOf: *URL\\(string"

status=0
if [ -d macos/Sources ]; then
    hits=$(grep -rn -E --include='*.swift' "${CODE}" macos/Sources | grep -v -E '^[^:]+:[0-9]+:[[:space:]]*//' || true)
    if [ -n "${hits}" ]; then
        while IFS= read -r line; do
            echo "::error::network code is not allowed (CON-06): ${line}"
        done <<<"${hits}"
        status=1
    fi
fi

# Entitlements and the Info.plist must not ask for network access or an ATS exception.
while IFS= read -r -d '' file; do
    if grep -q -E 'com\.apple\.security\.network\.(client|server)|NSAppTransportSecurity' "${file}"; then
        echo "::error file=${file}::network entitlement or ATS exception is not allowed (CON-06)"
        status=1
    fi
done < <(find . -path ./macos/.build -prune -o -path ./.git -prune -o \( -name '*.entitlements' -o -name 'Info.plist' -o -name 'project.yml' \) -type f -print0)

[ "${status}" -eq 0 ] && echo "Offline: OK (no network code or entitlements)"
exit "${status}"
