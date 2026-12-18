#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
artwork_test_directory=$(mktemp -d "${TMPDIR:-/tmp}/mac-beats-artwork-tests.XXXXXX")
trap 'rm -rf "$artwork_test_directory"' EXIT
swiftc -swift-version 6 Sources/VerciClone/ArtworkPalette.swift scripts/test-artwork.swift -o "$artwork_test_directory/ArtworkPaletteTests" -framework AppKit
"$artwork_test_directory/ArtworkPaletteTests"
