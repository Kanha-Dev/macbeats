#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
clock_test_directory=$(mktemp -d "${TMPDIR:-/tmp}/verci-clock-tests.XXXXXX")
trap 'rm -rf "$clock_test_directory"' EXIT
swiftc -swift-version 6 \
  Sources/VerciClone/ChromePlaybackReader.swift \
  scripts/test-clock.swift \
  -o "$clock_test_directory/ClockTests"
"$clock_test_directory/ClockTests"
