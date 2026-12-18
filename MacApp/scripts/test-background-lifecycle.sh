#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
task_output=$(mktemp -d "${TMPDIR:-/tmp}/macbeats-background-lifecycle.XXXXXX")
trap 'rm -rf "$task_output"' EXIT
swiftc -swift-version 6 Sources/VerciClone/MacBeatsApplicationLifecycle.swift Sources/VerciClone/MacBeatsStatusMenu.swift \
  scripts/test-background-lifecycle.swift -o "$task_output/BackgroundLifecycleTests" -framework AppKit
mkdir -p "$task_output/home"
CFFIXED_USER_HOME="$task_output/home" "$task_output/BackgroundLifecycleTests" "$@"
