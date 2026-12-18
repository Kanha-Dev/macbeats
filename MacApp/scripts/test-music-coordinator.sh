#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
music_fixture_dir=$(mktemp -d "${TMPDIR:-/tmp}/mac-beats-music.XXXXXX")
trap 'rm -rf "$music_fixture_dir"' EXIT
music_fixture_sources=(Sources/VerciClone/*.swift)
music_fixture_sources=("${(@)music_fixture_sources:#*/main.swift}")
cp "${music_fixture_sources[@]}" "$music_fixture_dir/"
cp scripts/test-music-coordinator.swift "$music_fixture_dir/Fixture.swift"
swiftc -swift-version 5 "$music_fixture_dir"/*.swift -o "$music_fixture_dir/MusicCoordinatorTests" \
  -framework AppKit -framework SwiftUI -framework MetalKit -framework CoreText -framework ImageIO -framework CoreAudio -framework IOKit
mkdir -p "$music_fixture_dir/home"
CFFIXED_USER_HOME="$music_fixture_dir/home" MAC_BEATS_FIXTURE_HOME="$music_fixture_dir/home" "$music_fixture_dir/MusicCoordinatorTests" "$@"
