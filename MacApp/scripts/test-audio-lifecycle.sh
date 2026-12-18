#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
audio_test_directory=$(mktemp -d "${TMPDIR:-/tmp}/verci-audio-lifecycle.XXXXXX")
trap 'rm -rf "$audio_test_directory"' EXIT
swiftc -swift-version 5 Sources/VerciClone/AudioEnergyAnalyzer.swift \
  Sources/VerciClone/ChromeAudioTap.swift scripts/test-audio-lifecycle.swift \
  -o "$audio_test_directory/AudioLifecycleTests"
"$audio_test_directory/AudioLifecycleTests"
