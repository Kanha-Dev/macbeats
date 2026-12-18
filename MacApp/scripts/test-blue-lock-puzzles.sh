#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
puzzle_test_directory=$(mktemp -d "${TMPDIR:-/tmp}/mac-beats-puzzle-tests.XXXXXX")
trap 'rm -rf "$puzzle_test_directory"' EXIT
puzzle_test_sources=(
  Sources/VerciClone/MacBeatsThemeArtworkBlueLockPuzzles.swift
  Sources/VerciClone/MacBeatsThemeArtworkBlueLockSketch.swift
  scripts/test-blue-lock-puzzles.swift
)
puzzle_frozen_sources=()
for puzzle_source in "${puzzle_test_sources[@]}"; do
  cp "$puzzle_source" "$puzzle_test_directory/${puzzle_source:t}"
  puzzle_frozen_sources+=("$puzzle_test_directory/${puzzle_source:t}")
done
puzzle_test_output="${1:-build/blue-lock-puzzle-tests}"
python3 - "$puzzle_test_directory" "$puzzle_test_output" <<'PY'
import hashlib,json,pathlib,sys
source=pathlib.Path(sys.argv[1]);out=pathlib.Path(sys.argv[2]);out.mkdir(parents=True,exist_ok=True)
data={p.name:hashlib.sha256(p.read_bytes()).hexdigest() for p in source.glob('*.swift')}
(out/'frozen-inputs.json').write_text(json.dumps(data,indent=2,sort_keys=True)+'\n')
PY
swiftc -swift-version 6 "${puzzle_frozen_sources[@]}" -o "$puzzle_test_directory/BlueLockPuzzleTests" \
  -framework AppKit -framework SwiftUI -framework ImageIO
mkdir -p "$puzzle_test_directory/home"
CFFIXED_USER_HOME="$puzzle_test_directory/home" "$puzzle_test_directory/BlueLockPuzzleTests" "$puzzle_test_output"
