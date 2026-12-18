#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
status_menu_test_directory=$(mktemp -d "${TMPDIR:-/tmp}/mac-beats-status-menu.XXXXXX")
trap 'rm -rf "$status_menu_test_directory"' EXIT
swiftc -swift-version 6 Sources/VerciClone/MacBeatsStatusMenu.swift scripts/test-status-menu.swift \
  -o "$status_menu_test_directory/StatusMenuTests" -framework AppKit
mkdir -p "$status_menu_test_directory/home"
CFFIXED_USER_HOME="$status_menu_test_directory/home" "$status_menu_test_directory/StatusMenuTests" "$@"
