#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
mkdir -p build
swiftc -swift-version 6 Sources/VerciClone/CoalescedMainRefresh.swift scripts/test-coalesced-refresh.swift -o build/test-coalesced-refresh
build/test-coalesced-refresh
