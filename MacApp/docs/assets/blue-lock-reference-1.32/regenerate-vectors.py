#!/usr/bin/env python3
"""Regenerate source-derived vector data offline; never runs in Mac Beats."""
import argparse
import hashlib
import json
import math
from pathlib import Path
import shutil
import subprocess

SOURCE_SHA256 = "2f29ea76520663b397282328ba4dd2fb545b95a476150f4114b7341324f3fcb4"

def run(*command):
    prefix = ["rtk", "proxy"] if shutil.which("rtk") else []
    subprocess.run(prefix + list(map(str, command)), check=True)

def rdp(points, epsilon):
    if len(points) < 3:
        return points
    a, b = points[0], points[-1]
    dx, dy = b[0] - a[0], b[1] - a[1]
    length = dx * dx + dy * dy
    def distance(point):
        q = 0 if length == 0 else max(0, min(1, ((point[0] - a[0]) * dx + (point[1] - a[1]) * dy) / length))
        return math.hypot(point[0] - a[0] - q * dx, point[1] - a[1] - q * dy)
    index, value = max(enumerate(map(distance, points)), key=lambda item: item[1])
    return rdp(points[:index + 1], epsilon)[:-1] + rdp(points[index:], epsilon) if value > epsilon else [a, b]

def simplify_closed(points, epsilon):
    middle = len(points) // 2
    return rdp(points[:middle + 1], epsilon)[:-1] + rdp(points[middle:] + [points[0]], epsilon)[:-1]

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    recipe = Path(__file__).resolve().parent
    photo = recipe / "isagi-photo.png"
    if hashlib.sha256(photo.read_bytes()).hexdigest() != SOURCE_SHA256:
        raise SystemExit("The exact reference photo failed its provenance hash.")
    output = args.output.resolve()
    output.mkdir(parents=True, exist_ok=True)
    run("swiftc", "-parse-as-library", recipe / "TraceReference.swift", "-o", output / "TraceReference")
    for mode in ["coarse", "fine", "dark", "middle", "skin"]:
        run(output / "TraceReference", photo, output / mode, mode)
    def contours(name):
        return json.loads((output / name / "trace.json").read_text())["contours"]
    fine = contours("fine")
    sets = {
        "outline": contours("coarse"),
        "detail": [item for item in fine if item["bounds"][2] * item["bounds"][3] < .11],
        "shadow": contours("middle"),
        "deep": contours("dark"),
        "skin": contours("skin"),
    }
    for name, paths in sets.items():
        epsilon = .0011 if name in ["outline", "detail"] else .0014 if name == "skin" else .0018
        for contour in paths:
            contour["points"] = simplify_closed(contour["points"], epsilon)
        paths[:] = [contour for contour in paths if len(contour["points"]) >= 3]
    encoded = {name: ";".join(" ".join(f"{round(x * 4095)},{round(y * 4095)}" for x, y in contour["points"]) for contour in paths) for name, paths in sets.items()}
    (output / "vector-data.json").write_text(json.dumps(sets, separators=(",", ":")))
    (output / "encoded.json").write_text(json.dumps(encoded))
    (output / "compiled-data.swift.fragment").write_text("\n".join(f'    private static let {name}Data = "{value}"' for name, value in encoded.items()) + "\n")
    expected = json.loads((recipe / "expected-encoded.json").read_text())
    identical = encoded == expected
    report = {"sourceSHA256": SOURCE_SHA256, "matchesCommittedVectors": identical, "contours": sum(len(paths) for paths in sets.values()), "points": sum(len(contour["points"]) for paths in sets.values() for contour in paths), "scope": "Offline native Vision contour generation. SDK changes may change contour ordering; committed production paths remain authoritative."}
    (output / "regeneration.json").write_text(json.dumps(report, indent=2) + "\n")
    print(json.dumps(report, indent=2))
    if not identical:
        raise SystemExit("Review SDK/version differences before replacing production constants.")

if __name__ == "__main__":
    main()
