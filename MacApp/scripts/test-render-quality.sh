#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/render-quality
refresh_clock_sources=()
[[ ! -f Sources/VerciClone/BeatsDisplayRefresh.swift ]] || refresh_clock_sources+=(Sources/VerciClone/BeatsDisplayRefresh.swift)
swiftc "${refresh_clock_sources[@]}" -swift-version 6 -parse-as-library Sources/VerciClone/WordVisualMap.swift Sources/VerciClone/LyricBackdropArtwork.swift Sources/VerciClone/LyricBackdropScene.swift Sources/VerciClone/LyricRenderer.swift Sources/VerciClone/ConstellationRenderer.swift Sources/VerciClone/RuntimeMetalView.swift scripts/test-render-quality.swift -o build/test-render-quality -framework AppKit -framework MetalKit -framework CoreText -framework ImageIO
build/test-render-quality "$@"

# The default quality group includes actual pooled bitmap-upload correctness.
# Keep existing focused --*-only runs bounded to their requested audit.
bitmap_upload_output="build/render-quality-1.9/bitmap-uploads"
bitmap_upload_run=1
for bitmap_argument in "$@"; do
    case "$bitmap_argument" in
        --output-directory=*) bitmap_upload_output="${bitmap_argument#--output-directory=}/bitmap-uploads" ;;
        --*-only) bitmap_upload_run=0 ;;
    esac
done
if [[ "$bitmap_upload_run" == 1 ]]; then
    zsh scripts/test-bitmap-uploads.sh "$bitmap_upload_output"
fi
