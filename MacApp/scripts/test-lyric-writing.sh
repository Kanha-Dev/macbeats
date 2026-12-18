#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
lyric_writing_directory=$(mktemp -d "${TMPDIR:-/tmp}/mac-beats-lyric-writing.XXXXXX")
trap 'rm -rf "$lyric_writing_directory"' EXIT
lyric_writing_sources=(Sources/VerciClone/*.swift)
lyric_writing_sources=("${(@)lyric_writing_sources:#*/main.swift}")
for lyric_writing_source in "${lyric_writing_sources[@]}"; do
  cp "$lyric_writing_source" "$lyric_writing_directory/${lyric_writing_source:t}"
done
cp scripts/test-lyric-writing.swift "$lyric_writing_directory/Fixture.swift"
swiftc -swift-version 5 "$lyric_writing_directory"/*.swift -o "$lyric_writing_directory/LyricWritingTests" \
  -framework AppKit -framework SwiftUI -framework MetalKit -framework CoreText -framework ImageIO -framework CoreAudio -framework IOKit
mkdir -p "$lyric_writing_directory/home"
CFFIXED_USER_HOME="$lyric_writing_directory/home" MAC_BEATS_FIXTURE_HOME="$lyric_writing_directory/home" \
  "$lyric_writing_directory/LyricWritingTests"
