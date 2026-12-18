#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
source_report_test_directory=$(mktemp -d "${TMPDIR:-/tmp}/mac-beats-source-report.XXXXXX")
trap 'rm -rf "$source_report_test_directory"' EXIT
swiftc -swift-version 6 Sources/VerciClone/LyricsModels.swift Sources/VerciClone/LyricSourcePolicy.swift \
  scripts/test-source-report.swift -o "$source_report_test_directory/SourceReportTests"
"$source_report_test_directory/SourceReportTests"
