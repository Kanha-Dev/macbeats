#!/bin/bash
set -euo pipefail
task_root="$(cd "$(dirname "$0")/.." && pwd)"
task_output="${TMPDIR:-/tmp}/MacBeatsCoreChecks-$$"
trap 'rm -rf "$task_output"' EXIT
mkdir -p "$task_output"
task_core="$task_root/Packages/MacBeatsCore"
task_sources=("$task_core"/Sources/MacBeatsCore/Generated/*.swift "$task_core"/Sources/MacBeatsCore/MobileLyrics.swift "$task_core"/Sources/MacBeatsCore/MobilePlayback.swift)
swiftc -swift-version 6 "${task_sources[@]}" "$task_core/Tests/CoreChecks.swift" -o "$task_output/CoreChecks"
"$task_output/CoreChecks"
swiftc -swift-version 6 "$task_root/LiveActivity/MobileActivitySnapshot.swift" "$task_root/Tests/MobileActivityChecks.swift" -o "$task_output/ActivityChecks"
"$task_output/ActivityChecks"
swiftc -swift-version 6 "$task_root/Shared/MobileConnectionConfiguration.swift" "$task_root/Tests/MobileConnectionChecks.swift" -o "$task_output/ConnectionChecks"
"$task_output/ConnectionChecks"
if [ -f "$task_root/Tests/ProductionLyricsChecks.swift" ]; then
    swiftc -swift-version 6 "$task_core"/Sources/MacBeatsCore/Generated/*.swift "$task_root/Tests/ProductionLyricsChecks.swift" -o "$task_output/ProductionLyricsChecks"
    "$task_output/ProductionLyricsChecks"
fi
if [ -f "$task_root/Tests/ProviderCacheChecks.swift" ]; then
    swiftc -swift-version 6 "$task_core"/Sources/MacBeatsCore/Generated/*.swift "$task_root/Tests/ProviderCacheChecks.swift" -o "$task_output/ProviderCacheChecks"
    "$task_output/ProviderCacheChecks"
fi
printf '%s\n' 'Portable pure Foundation checks passed. This does not compile iOS-only APIs.'
