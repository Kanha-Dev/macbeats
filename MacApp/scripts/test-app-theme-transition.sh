#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
theme_transition_directory=$(mktemp -d "${TMPDIR:-/tmp}/mac-beats-theme-transition.XXXXXX")
trap 'rm -rf "$theme_transition_directory"' EXIT
theme_transition_sources=()
for theme_transition_source in Sources/VerciClone/*.swift; do
  [[ "${theme_transition_source:t}" != main.swift ]] || continue
  cp "$theme_transition_source" "$theme_transition_directory/${theme_transition_source:t}"
  theme_transition_sources+=("$theme_transition_directory/${theme_transition_source:t}")
done
cp scripts/test-app-theme-transition.swift "$theme_transition_directory/test-app-theme-transition.swift"
swiftc -swift-version 5 "${theme_transition_sources[@]}" "$theme_transition_directory/test-app-theme-transition.swift" \
  -o "$theme_transition_directory/AppThemeTransitionTests" \
  -framework AppKit -framework SwiftUI -framework MetalKit -framework CoreText -framework ImageIO
mkdir -p "$theme_transition_directory/home"
CFFIXED_USER_HOME="$theme_transition_directory/home" "$theme_transition_directory/AppThemeTransitionTests"
