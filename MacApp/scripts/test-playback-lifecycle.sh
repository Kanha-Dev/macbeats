#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
playback_lifecycle_directory=$(mktemp -d "${TMPDIR:-/tmp}/mac-beats-playback-lifecycle.XXXXXX")
trap 'rm -rf "$playback_lifecycle_directory"' EXIT
playback_lifecycle_sources=(Sources/VerciClone/*.swift)
playback_lifecycle_sources=("${(@)playback_lifecycle_sources:#*/main.swift}")
for playback_lifecycle_source in "${playback_lifecycle_sources[@]}"; do
  cp "$playback_lifecycle_source" "$playback_lifecycle_directory/${playback_lifecycle_source:t}"
done
cp scripts/test-playback-lifecycle.swift "$playback_lifecycle_directory/Fixture.swift"
swiftc -swift-version 5 "$playback_lifecycle_directory"/*.swift -o "$playback_lifecycle_directory/PlaybackLifecycleTests" \
  -framework AppKit -framework SwiftUI -framework MetalKit -framework CoreText -framework ImageIO -framework CoreAudio -framework IOKit
mkdir -p "$playback_lifecycle_directory/home"
CFFIXED_USER_HOME="$playback_lifecycle_directory/home" MAC_BEATS_FIXTURE_HOME="$playback_lifecycle_directory/home" "$playback_lifecycle_directory/PlaybackLifecycleTests" "$@"
