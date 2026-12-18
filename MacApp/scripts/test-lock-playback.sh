#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
lock_playback_directory=$(mktemp -d "${TMPDIR:-/tmp}/mac-beats-lock-playback.XXXXXX")
trap 'rm -rf "$lock_playback_directory"' EXIT
lock_playback_sources=(Sources/VerciClone/*.swift)
lock_playback_sources=("${(@)lock_playback_sources:#*/main.swift}")
for lock_playback_source in "${lock_playback_sources[@]}"; do
  cp "$lock_playback_source" "$lock_playback_directory/${lock_playback_source:t}"
done
cp scripts/test-lock-playback.swift "$lock_playback_directory/Fixture.swift"
swiftc -swift-version 5 "$lock_playback_directory"/*.swift -o "$lock_playback_directory/LockPlaybackTests" \
  -framework AppKit -framework SwiftUI -framework MetalKit -framework CoreText -framework ImageIO -framework CoreAudio -framework IOKit
mkdir -p "$lock_playback_directory/home"
CFFIXED_USER_HOME="$lock_playback_directory/home" MAC_BEATS_FIXTURE_HOME="$lock_playback_directory/home" "$lock_playback_directory/LockPlaybackTests"
