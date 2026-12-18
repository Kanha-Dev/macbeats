#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/perimeter-light
refresh_clock_sources=()
[[ ! -f Sources/VerciClone/BeatsDisplayRefresh.swift ]] || refresh_clock_sources+=(Sources/VerciClone/BeatsDisplayRefresh.swift)
swiftc "${refresh_clock_sources[@]}" -swift-version 6 -parse-as-library Sources/VerciClone/AmbientLightView.swift scripts/test-perimeter-light.swift -o build/test-perimeter-light -framework AppKit -framework MetalKit -framework ImageIO
build/test-perimeter-light "${1:-build/perimeter-light}"
