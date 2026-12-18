#!/bin/zsh
set -euo pipefail
theme_interaction_scripts="${0:A:h}"
export MACBEATS_THEME_FIXTURE_SWIFT="$theme_interaction_scripts/test-theme-interactions.swift"
exec zsh "$theme_interaction_scripts/test-theme-illustrations.sh" "${1:-build/theme-interactions-1.37}"
