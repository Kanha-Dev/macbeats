#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
setup_test_directory=$(mktemp -d "${TMPDIR:-/tmp}/mac-beats-setup.XXXXXX")
trap 'rm -rf "$setup_test_directory"' EXIT
swiftc -swift-version 5 Sources/VerciClone/MacBeatsChromeSetup.swift scripts/test-music-setup-installer.swift -o "$setup_test_directory/SetupTests"
"$setup_test_directory/SetupTests"
