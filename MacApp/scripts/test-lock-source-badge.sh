#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
lock_source_badge_test_directory=$(mktemp -d "${TMPDIR:-/tmp}/mac-beats-lock-source-badge-tests.XXXXXX")
trap 'rm -rf "$lock_source_badge_test_directory"' EXIT
lock_source_badge_sources=(
  Sources/VerciClone/WordVisualMap.swift Sources/VerciClone/LyricBackdropArtwork.swift Sources/VerciClone/LyricBackdropScene.swift Sources/VerciClone/LyricRenderer.swift
  Sources/VerciClone/ConstellationRenderer.swift Sources/VerciClone/RuntimeMetalView.swift
  Sources/VerciClone/AmbientLightView.swift Sources/VerciClone/LyricsModels.swift Sources/VerciClone/AppSettings.swift Sources/VerciClone/LyricRomanizer.swift Sources/VerciClone/LyricSourcePolicy.swift Sources/VerciClone/DisplayTopology.swift
  Sources/VerciClone/LumnDashboard.swift Sources/VerciClone/MacBeatsLockControls.swift
  Sources/VerciClone/MacBeatsLyricModeView.swift Sources/VerciClone/LyricSceneWallpaper.swift Sources/VerciClone/LockModeTransition.swift
  Sources/VerciClone/LockScreenSpace.swift Sources/VerciClone/OverlayController.swift Sources/VerciClone/ImmersiveSceneLayout.swift
  scripts/test-lock-source-badge.swift
)
# Isolate this harness from concurrent renderer work in the shared checkout.
for lock_source_badge_source in "${lock_source_badge_sources[@]}"; do
  cp "$lock_source_badge_source" "$lock_source_badge_test_directory/${lock_source_badge_source:t}"
done
refresh_clock_sources=()
[[ ! -f Sources/VerciClone/BeatsDisplayRefresh.swift ]] || refresh_clock_sources+=(Sources/VerciClone/BeatsDisplayRefresh.swift)
swiftc "${refresh_clock_sources[@]}" -swift-version 6 "$lock_source_badge_test_directory"/*.swift \
  -o "$lock_source_badge_test_directory/LockSourceBadgeTests" \
  -framework AppKit -framework MetalKit -framework CoreText -framework ImageIO
"$lock_source_badge_test_directory/LockSourceBadgeTests" "${1:-build/lock-source-badge}"
