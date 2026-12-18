#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
source_report_integration_directory=$(mktemp -d "${TMPDIR:-/tmp}/mac-beats-source-report-integration.XXXXXX")
trap 'rm -rf "$source_report_integration_directory"' EXIT
source_report_integration_sources=(Sources/VerciClone/*.swift)
source_report_integration_sources=("${(@)source_report_integration_sources:#*/main.swift}")
for source_report_integration_source in "${source_report_integration_sources[@]}"; do
  cp "$source_report_integration_source" "$source_report_integration_directory/${source_report_integration_source:t}"
done
cp scripts/test-source-report-integration.swift "$source_report_integration_directory/Fixture.swift"
swiftc -swift-version 5 "$source_report_integration_directory"/*.swift -o "$source_report_integration_directory/SourceReportIntegrationTests" \
  -framework AppKit -framework SwiftUI -framework MetalKit -framework CoreText -framework ImageIO -framework CoreAudio -framework IOKit
mkdir -p "$source_report_integration_directory/home"
CFFIXED_USER_HOME="$source_report_integration_directory/home" MAC_BEATS_FIXTURE_HOME="$source_report_integration_directory/home" \
  "$source_report_integration_directory/SourceReportIntegrationTests"
