#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
romanization_directory=$(mktemp -d "${TMPDIR:-/tmp}/mac-beats-romanization.XXXXXX")
trap 'rm -rf "$romanization_directory"' EXIT
swiftc -swift-version 6 Sources/VerciClone/LyricsModels.swift Sources/VerciClone/LyricRomanizer.swift \
  scripts/test-romanization.swift -o "$romanization_directory/Checks" -framework NaturalLanguage
"$romanization_directory/Checks"
