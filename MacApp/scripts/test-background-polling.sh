#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
background_polling_directory=$(mktemp -d "${TMPDIR:-/tmp}/mac-beats-background-polling.XXXXXX")
trap 'rm -rf "$background_polling_directory"' EXIT
swiftc -swift-version 6 Sources/VerciClone/PlaybackPollingCadence.swift scripts/test-background-polling.swift -o "$background_polling_directory/Checks"
"$background_polling_directory/Checks"
