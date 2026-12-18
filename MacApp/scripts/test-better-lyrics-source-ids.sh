#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
better_id_test_directory=$(mktemp -d "${TMPDIR:-/tmp}/mac-beats-better-ids.XXXXXX")
trap 'rm -rf "$better_id_test_directory"' EXIT
swiftc -O -swift-version 6 Sources/VerciClone/LyricsModels.swift Sources/VerciClone/LyricSourcePolicy.swift Sources/VerciClone/TTMLLyricsParser.swift Sources/VerciClone/QRCLyricsParser.swift Sources/VerciClone/SuppliedLyricReadings.swift Sources/VerciClone/LyricsProvider.swift scripts/test-better-lyrics-source-ids.swift -o "$better_id_test_directory/BetterLyricsSourceIDTests"
"$better_id_test_directory/BetterLyricsSourceIDTests" "$@"
