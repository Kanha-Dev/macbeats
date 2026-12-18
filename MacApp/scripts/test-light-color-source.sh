#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
light_fixture_dir=$(mktemp -d "${TMPDIR:-/tmp}/mac-beats-light-colors.XXXXXX")
trap 'rm -rf "$light_fixture_dir"' EXIT
light_fixture_sources=(Sources/VerciClone/*.swift)
light_fixture_sources=("${(@)light_fixture_sources:#*/main.swift}")
cp "${light_fixture_sources[@]}" "$light_fixture_dir/"
cp scripts/test-light-color-source.swift "$light_fixture_dir/Fixture.swift"
swiftc -swift-version 5 "$light_fixture_dir"/*.swift -o "$light_fixture_dir/LightColorTests" \
  -framework AppKit -framework SwiftUI -framework MetalKit -framework CoreText -framework ImageIO -framework CoreAudio -framework IOKit
mkdir -p "$light_fixture_dir/home"
CFFIXED_USER_HOME="$light_fixture_dir/home" MAC_BEATS_FIXTURE_HOME="$light_fixture_dir/home" "$light_fixture_dir/LightColorTests" "$@"
