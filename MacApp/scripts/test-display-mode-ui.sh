#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
display_ui_test_directory=$(mktemp -d "${TMPDIR:-/tmp}/mac-beats-display-ui.XXXXXX")
trap 'rm -rf "$display_ui_test_directory"' EXIT
display_ui_sources=()
for display_ui_source in Sources/VerciClone/*.swift; do
  [[ "${display_ui_source:t}" != main.swift ]] || continue
  cp "$display_ui_source" "$display_ui_test_directory/${display_ui_source:t}"
  display_ui_sources+=("$display_ui_test_directory/${display_ui_source:t}")
done
cp scripts/test-display-mode-ui.swift "$display_ui_test_directory/test-display-mode-ui.swift"
swiftc -swift-version 5 "${display_ui_sources[@]}" "$display_ui_test_directory/test-display-mode-ui.swift" \
  -o "$display_ui_test_directory/DisplayModeUITests" \
  -framework AppKit -framework SwiftUI -framework MetalKit -framework CoreText -framework ImageIO
mkdir -p "$display_ui_test_directory/home"
CFFIXED_USER_HOME="$display_ui_test_directory/home" "$display_ui_test_directory/DisplayModeUITests"
