#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
source_capability_test_directory=$(mktemp -d "${TMPDIR:-/tmp}/mac-beats-source-capabilities.XXXXXX")
trap 'rm -rf "$source_capability_test_directory"' EXIT
source_capability_sources=(Sources/VerciClone/LyricsModels.swift Sources/VerciClone/LyricSourcePolicy.swift Sources/VerciClone/TTMLLyricsParser.swift Sources/VerciClone/QRCLyricsParser.swift scripts/test-source-capabilities.swift)
source_capability_frozen=()
for source_capability_file in "${source_capability_sources[@]}"; do
  cp "$source_capability_file" "$source_capability_test_directory/${source_capability_file:t}"
  source_capability_frozen+=("$source_capability_test_directory/${source_capability_file:t}")
done
swiftc -swift-version 6 "${source_capability_frozen[@]}" -o "$source_capability_test_directory/SourceCapabilities"
"$source_capability_test_directory/SourceCapabilities"
