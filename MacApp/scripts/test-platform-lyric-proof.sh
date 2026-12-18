#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
platform_proof_directory=$(mktemp -d "${TMPDIR:-/tmp}/mac-beats-platform-proof.XXXXXX")
trap 'rm -rf "$platform_proof_directory"' EXIT
swiftc -swift-version 6 Sources/VerciClone/LyricsModels.swift \
  Sources/VerciClone/LyricSourcePolicy.swift Sources/VerciClone/TTMLLyricsParser.swift \
  Sources/VerciClone/QRCLyricsParser.swift Sources/VerciClone/SuppliedLyricReadings.swift Sources/VerciClone/LyricsProvider.swift \
  scripts/test-platform-lyric-proof.swift \
  -o "$platform_proof_directory/PlatformLyricProofTests"
"$platform_proof_directory/PlatformLyricProofTests"
