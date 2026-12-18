#!/usr/bin/env python3
"""Run isolated Mac Beats checks and retain concise machine-readable evidence."""
import argparse
import datetime
import json
import os
from pathlib import Path
import signal
import subprocess
import sys
import time


ROOT = Path(__file__).resolve().parent.parent
CORE = [
    ("extension", ["node", "--test", *[str(p.relative_to(ROOT)) for p in sorted((ROOT / "Extension").glob("*.test.mjs"))]]),
    ("native-host", ["python3", "scripts/test-bridge.py", "--binary", "build/Mac Beats.app/Contents/MacOS/VerciBridge"]),
    *[(name, ["zsh", "scripts/test-" + name + ".sh"]) for name in [
        "lyrics", "clock", "platform-lyric-proof", "source-policies", "source-report",
        "native-youtube-lyrics", "source-capabilities", "ttml-word-preservation",
        "automatic-source-order", "better-lyrics-source-ids", "music-playback-router",
        "native-music-players", "safari-players", "setup-installer"]],
    ("chrome-registration", ["python3", "scripts/test-cli-chrome-registration.py"]),
]
FULL = [(name, ["zsh", "scripts/test-" + name + ".sh"]) for name in [
    "romanization", "supplied-readings", "lyric-writing",
    "background-polling", "background-lifecycle",
    "music-setup-installer", "music-app-settings", "music-coordinator", "source-report-integration", "browser-lyrics",
    "lock-playback", "playback-lifecycle", "status-menu", "displays", "display-lyric-mode", "display-mode-ui", "immersive-layout", "audio-lifecycle",
    "audio-sources", "coalesced-refresh", "presentation",
    "lock-controls", "lock-layering", "lock-source-badge", "light-color-source", "settings-workbench", "release-ui", "appearance-galleries",
    "ui-responsiveness", "desktop-layout", "now-playing-layout", "preference-galleries",
    "app-themes", "app-theme-transition", "preview-clock-lifecycle", "display-profile-sharing", "scene-wallpapers", "lyric-backdrops", "hinata-motion", "blue-lock-puzzles", "theme-illustrations", "theme-motion", "theme-workbench", "theme-interactions"]]
FULL.append(("personal-data", ["python3", "scripts/test-personal-data.py"]))
FULL.append(("release-payload", ["python3", "scripts/test-release-payload.py"]))
FULL.append(("project-harness", ["python3", "scripts/test-project-harness.py"]))
FULL.append(("inactive-player-expansion", ["zsh", "scripts/test-inactive-player-expansion.sh"]))
FULL.extend((name, ["zsh", "scripts/test-" + name + ".sh"]) for name in [
    "render-quality", "style-handoff", "style-entry", "raster-motion-audit", "blue-motion", "blue-cue-legibility", "punk-legibility",
    "perimeter-light", "wave-variants", "ambient-preview-canvas", "blue-lock-designs", "design-settings", "design-wiring", "live-presentation", "mode-preview", "mode-transition",
    "lyric-art-variants", "wallpaper-variants", "wallpaper-categories", "wallpaper-filters", "lyric-mode-assets", "wallpaper-complements", "display-refresh", "row-metric-cache", "naruto-rendering", "naruto-optimized-motion", "lyric-mode-focus", "album-wallpaper", "lyric-rest", "lyric-rest-transition", "wave-perimeter", "native-lyric-rest", "naruto-line-motion", "native-word-motion", "lyric-mode-entry-clipping",
])


def run_group(command, *, cwd=ROOT, timeout=240):
    """Bound an isolated fixture and its subprocesses, including shell wrappers."""
    process = subprocess.Popen(command, cwd=cwd, stdout=subprocess.PIPE,
                               stderr=subprocess.PIPE, text=True, start_new_session=True)
    try:
        stdout, stderr = process.communicate(timeout=timeout)
        return process.returncode, stdout + stderr
    except subprocess.TimeoutExpired:
        # This session belongs only to this fixture. A shell wrapper may die
        # before its native child; terminate the whole group even in that case.
        try:
            os.killpg(process.pid, signal.SIGTERM)
        except ProcessLookupError:
            pass
        try:
            stdout, stderr = process.communicate(timeout=1)
        except subprocess.TimeoutExpired:
            try:
                os.killpg(process.pid, signal.SIGKILL)
            except ProcessLookupError:
                pass
            stdout, stderr = process.communicate(timeout=1)
        return 124, f"Fixture timed out after {timeout} seconds; its process group was stopped.\n" + stdout + stderr


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--full", action="store_true")
    parser.add_argument("--output", type=Path, default=ROOT / "build/validation-current")
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)
    report = {"startedAtUTC": datetime.datetime.now(datetime.timezone.utc).isoformat(),
              "scope": "Isolated fixtures; no installed playback, permissions or user settings changed",
              "suite": "full" if args.full else "core", "results": []}
    for name, command in CORE + (FULL if args.full else []):
        command = list(command)
        if name in {"music-app-settings", "music-coordinator", "lock-layering", "playback-lifecycle", "displays", "display-lyric-mode", "lyric-mode-focus", "lyric-rest", "lyric-rest-transition", "album-wallpaper"}:
            command.append(str(args.output.resolve() / "artifacts" / name))
        elif name == "status-menu":
            command.append(str(args.output.resolve() / "artifacts" / "status-menu.json"))
        start = time.monotonic()
        try:
            code, output = run_group(command)
        except OSError as error:
            code, output = 127, str(error)
        (args.output / (name + ".log")).write_text(output)
        row = {"name": name, "command": command, "exitCode": code,
               "seconds": round(time.monotonic() - start, 3), "log": name + ".log"}
        report["results"].append(row)
        report["allPassed"] = all(item["exitCode"] == 0 for item in report["results"])
        (args.output / "verification.json").write_text(json.dumps(report, indent=2) + "\n")
        print(("PASS " if code == 0 else "FAIL ") + name + " (" + str(row["seconds"]) + "s)", flush=True)
        if code:
            print(output[-6000:], flush=True)
    print("Report: " + str(args.output / "verification.json"), flush=True)
    return 0 if report["allPassed"] else 1


if __name__ == "__main__":
    sys.exit(main())
