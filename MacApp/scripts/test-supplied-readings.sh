#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
supplied_reading_directory=$(mktemp -d "${TMPDIR:-/tmp}/mac-beats-supplied-readings.XXXXXX")
trap 'rm -rf "$supplied_reading_directory"' EXIT
swiftc -swift-version 6 Sources/VerciClone/LyricsModels.swift Sources/VerciClone/LyricSourcePolicy.swift \
  Sources/VerciClone/TTMLLyricsParser.swift Sources/VerciClone/QRCLyricsParser.swift \
  Sources/VerciClone/SuppliedLyricReadings.swift Sources/VerciClone/LyricsProvider.swift \
  scripts/test-supplied-readings.swift -o "$supplied_reading_directory/Checks"
"$supplied_reading_directory/Checks"
