#!/bin/bash
# Run this on the destination Mac after installing full Xcode + an iOS SDK.
# Does not sign, install, select a developer team, or change xcode-select.
set -euo pipefail
task_root="$(cd "$(dirname "$0")/.." && pwd)"
task_output="$task_root/Validation"
mkdir -p "$task_output"
task_stage='Xcode availability'
# A failed rerun must never leave a previous PASS result behind.
printf '%s\n' 'IN PROGRESS: validation has not completed.' > "$task_output/RESULT.txt"
trap 'task_status=$?; if [ "$task_status" -ne 0 ]; then printf "%s\n" "FAILED: $task_stage (exit $task_status). See the adjacent logs." "PENDING: native builds, signing and physical-device tests are not established by this run." > "$task_output/RESULT.txt"; fi' EXIT
if ! xcodebuild -version > "$task_output/xcode-version.txt" 2>&1; then
    cat "$task_output/xcode-version.txt"
    printf '%s\n' 'Full Xcode is required. Select Xcode in Settings → Locations → Command Line Tools, then retry.' >&2
    exit 2
fi
task_stage='portable project and core checks'
python3 "$task_root/Tools/check-project.py" "$@" | tee "$task_output/project-checks.txt"
bash "$task_root/Tools/check-core.sh" | tee "$task_output/core-checks.txt"
task_stage='native Xcode target discovery'
xcodebuild -list -json -project "$task_root/MacBeatsMobile.xcodeproj" > "$task_output/xcode-targets.json" 2> "$task_output/xcode-targets.stderr.txt"
task_args=(-project "$task_root/MacBeatsMobile.xcodeproj" -scheme "Mac Beats Mobile" -configuration Debug -derivedDataPath "$task_output/DerivedData" CODE_SIGNING_ALLOWED=NO)
# SDK build only. A generic destination does not launch a Simulator or test a device.
task_stage='generic iOS Simulator SDK build'
xcodebuild "${task_args[@]}" -destination 'generic/platform=iOS Simulator' build > "$task_output/simulator-build.log" 2>&1 || {
    tail -80 "$task_output/simulator-build.log"; exit 3;
}
task_stage='unsigned generic iOS device SDK build'
xcodebuild "${task_args[@]}" -destination 'generic/platform=iOS' build > "$task_output/device-build.log" 2>&1 || {
    tail -80 "$task_output/device-build.log"; exit 4;
}
printf '%s\n' 'PASS: project checks, pure core checks, generic iOS Simulator SDK build and unsigned iOS SDK build.' \
    'PENDING: provisioning, installation, service authorization, locked-device actions, StandBy and suspended playback.' \
    > "$task_output/RESULT.txt"
cat "$task_output/RESULT.txt"
