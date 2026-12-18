#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
audio_test_directory=$(mktemp -d "${TMPDIR:-/tmp}/mac-beats-audio-sources.XXXXXX")
trap 'rm -rf "$audio_test_directory"' EXIT
swiftc -swift-version 5 Sources/VerciClone/AudioEnergyAnalyzer.swift \
  Sources/VerciClone/ChromeAudioTap.swift scripts/test-audio-sources.swift \
  -o "$audio_test_directory/AudioSourceTests"
"$audio_test_directory/AudioSourceTests"
