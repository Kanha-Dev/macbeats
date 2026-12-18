#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
release_ui_directory=$(mktemp -d "${TMPDIR:-/tmp}/mac-beats-release-ui.XXXXXX")
trap 'rm -rf "$release_ui_directory"' EXIT
release_ui_sources=()
for release_ui_file in Sources/VerciClone/*.swift; do
  [[ "${release_ui_file:t}" != main.swift ]] || continue
  cp "$release_ui_file" "$release_ui_directory/${release_ui_file:t}"
  release_ui_sources+=("$release_ui_directory/${release_ui_file:t}")
done
swiftc -swift-version 5 "${release_ui_sources[@]}" scripts/test-release-ui.swift -o "$release_ui_directory/ReleaseUITests" \
  -framework AppKit -framework SwiftUI -framework MetalKit -framework CoreText -framework ImageIO
mkdir -p "$release_ui_directory/home"
CFFIXED_USER_HOME="$release_ui_directory/home" "$release_ui_directory/ReleaseUITests" "$@"
