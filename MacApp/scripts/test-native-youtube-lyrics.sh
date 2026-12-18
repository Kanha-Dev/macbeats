#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
mkdir -p build
swiftc -swift-version 6 Sources/VerciClone/ChromePlaybackReader.swift Sources/VerciClone/LyricsModels.swift Sources/VerciClone/LyricSourcePolicy.swift Sources/VerciClone/TTMLLyricsParser.swift Sources/VerciClone/QRCLyricsParser.swift Sources/VerciClone/SuppliedLyricReadings.swift Sources/VerciClone/LyricsProvider.swift Sources/VerciClone/NativeYouTubeLyrics.swift scripts/test-native-youtube-lyrics.swift -o build/NativeYouTubeLyricsTests
build/NativeYouTubeLyricsTests
