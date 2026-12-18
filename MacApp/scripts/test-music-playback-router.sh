#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
router_test_directory=$(mktemp -d "${TMPDIR:-/tmp}/mac-beats-playback-router.XXXXXX")
trap 'rm -rf "$router_test_directory"' EXIT
swiftc -swift-version 5 Sources/VerciClone/ChromePlaybackReader.swift \
  Sources/VerciClone/MusicPlaybackRouter.swift scripts/test-music-playback-router.swift \
  -o "$router_test_directory/PlaybackRouterTests"
"$router_test_directory/PlaybackRouterTests"
