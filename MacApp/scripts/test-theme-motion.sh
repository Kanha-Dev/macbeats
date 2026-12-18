#!/bin/zsh
set -euo pipefail
theme_motion_scripts="${0:A:h}"
export MACBEATS_THEME_FIXTURE_SWIFT="$theme_motion_scripts/test-theme-motion.swift"
exec zsh "$theme_motion_scripts/test-theme-illustrations.sh" "${1:-build/theme-motion-1.21}"
