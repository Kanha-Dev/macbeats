#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
native_test_directory=$(mktemp -d "${TMPDIR:-/tmp}/mac-beats-native-players.XXXXXX")
trap 'rm -rf "$native_test_directory"' EXIT
swiftc -swift-version 5 Sources/VerciClone/ChromePlaybackReader.swift \
  Sources/VerciClone/NativeMusicPlayers.swift scripts/test-native-music-players.swift \
  -o "$native_test_directory/NativeMusicPlayerTests"
"$native_test_directory/NativeMusicPlayerTests"
