#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
preference_test_directory=$(mktemp -d "${TMPDIR:-/tmp}/mac-beats-preferences.XXXXXX")
trap 'rm -rf "$preference_test_directory"' EXIT
preference_sources=()
preference_source_root="${MACBEATS_UI_SOURCE_ROOT:-$PWD}"
for preference_source in "$preference_source_root"/Sources/VerciClone/*.swift; do
  [[ "${preference_source:t}" != main.swift ]] || continue
  cp "$preference_source" "$preference_test_directory/${preference_source:t}"
  preference_sources+=("$preference_test_directory/${preference_source:t}")
done
cp scripts/test-preference-galleries.swift "$preference_test_directory/test-preference-galleries.swift"
swiftc -swift-version 5 "${preference_sources[@]}" "$preference_test_directory/test-preference-galleries.swift" \
  -o "$preference_test_directory/PreferenceGalleryTests" \
  -framework AppKit -framework SwiftUI -framework MetalKit -framework CoreText -framework ImageIO
if [[ -n "${MACBEATS_UI_BUILD_ONLY:-}" ]]; then
  mkdir -p "${MACBEATS_UI_BUILD_ONLY:h}"
  cp "$preference_test_directory/PreferenceGalleryTests" "$MACBEATS_UI_BUILD_ONLY"
  print "Compiled preference fixture: $MACBEATS_UI_BUILD_ONLY"
  exit 0
fi
mkdir -p "$preference_test_directory/home"
CFFIXED_USER_HOME="$preference_test_directory/home" "$preference_test_directory/PreferenceGalleryTests" "$@"
