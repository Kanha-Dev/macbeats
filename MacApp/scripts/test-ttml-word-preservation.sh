#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
ttml_preservation_directory=$(mktemp -d "${TMPDIR:-/tmp}/mac-beats-ttml-preservation.XXXXXX")
trap 'rm -rf "$ttml_preservation_directory"' EXIT
swiftc -O -swift-version 6 Sources/VerciClone/LyricsModels.swift Sources/VerciClone/TTMLLyricsParser.swift \
  scripts/test-ttml-word-preservation.swift -o "$ttml_preservation_directory/TTMLWordPreservationTests"
"$ttml_preservation_directory/TTMLWordPreservationTests"
