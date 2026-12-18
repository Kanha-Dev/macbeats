#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
browser_test_directory=$(mktemp -d "${TMPDIR:-/tmp}/mac-beats-browser-tests.XXXXXX")
trap 'rm -rf "$browser_test_directory"' EXIT
swiftc -swift-version 5 \
  Sources/VerciClone/BrowserLyricsPublisher.swift \
  Sources/VerciClone/ChromePlaybackReader.swift \
  Sources/VerciClone/LyricsModels.swift \
  scripts/test-browser-lyrics.swift \
  -o "$browser_test_directory/BrowserLyricsTests"
"$browser_test_directory/BrowserLyricsTests"
