#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
mkdir -p build
swiftc -swift-version 6 Sources/VerciClone/LyricsModels.swift Sources/VerciClone/QRCLyricsParser.swift scripts/test-qrc-parser.swift -o build/QRCTests
build/QRCTests "$@"
