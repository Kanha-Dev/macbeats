#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
if [[ -n "${MAC_BEATS_SAFARI_TEST_OUTPUT:-}" ]]; then
  safari_test_directory="$MAC_BEATS_SAFARI_TEST_OUTPUT"
  mkdir -p "$safari_test_directory"
else
  safari_test_directory=$(mktemp -d "${TMPDIR:-/tmp}/mac-beats-safari-players.XXXXXX")
  trap 'rm -rf "$safari_test_directory"' EXIT
fi
swiftc -swift-version 5 Sources/VerciClone/ChromePlaybackReader.swift \
  Sources/VerciClone/NativeMusicPlayers.swift Sources/VerciClone/SafariMusicPlayers.swift \
  scripts/test-safari-players.swift -o "$safari_test_directory/SafariPlayerTests"
"$safari_test_directory/SafariPlayerTests" "$safari_test_directory"
node "$safari_test_directory/bridge-test.mjs"
