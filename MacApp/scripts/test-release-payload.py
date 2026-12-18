#!/usr/bin/env python3
"""Reject stale or changed distributable resources in disposable bundle copies."""
import argparse
import importlib.util
from pathlib import Path
import shutil
import tempfile

ROOT = Path(__file__).resolve().parent.parent
spec = importlib.util.spec_from_file_location("package_dmg", ROOT / "scripts/package-dmg.py")
package = importlib.util.module_from_spec(spec)
spec.loader.exec_module(package)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--app", type=Path, default=ROOT / "build/Mac Beats.app")
    args = parser.parse_args()
    package.verify_current_resources(args.app)
    scenarios = ["stale-bridge", "changed-bridge", "missing-bridge", "nested-bridge", "stale-paint", "changed-paint", "changed-privacy"]
    with tempfile.TemporaryDirectory(prefix="MacBeatsPayloadFixture-") as directory:
        for scenario in scenarios:
            app = Path(directory) / scenario / "Mac Beats.app"
            shutil.copytree(args.app / "Contents/Resources", app / "Contents/Resources")
            resources = app / "Contents/Resources"
            bridge = resources / "ChromeExtension/content.js"
            paint = next(resources.glob("*Paint.png"))
            if scenario == "stale-bridge": (resources / "ChromeExtension/retired.js").write_text("// retired")
            elif scenario == "changed-bridge": bridge.write_bytes(bridge.read_bytes() + b"\n// old cached version")
            elif scenario == "missing-bridge": bridge.unlink()
            elif scenario == "nested-bridge":
                (resources / "ChromeExtension/old").mkdir()
                (resources / "ChromeExtension/old/content.js").write_text("// stale nested file")
            elif scenario == "stale-paint": shutil.copy2(paint, resources / "RetiredPaint.png")
            elif scenario == "changed-paint": paint.write_bytes(paint.read_bytes() + b"old")
            elif scenario == "changed-privacy": (resources / "PrivacyInfo.xcprivacy").write_text("stale manifest")
            try:
                package.verify_current_resources(app)
            except (RuntimeError, FileNotFoundError):
                continue
            raise AssertionError("Stale/changed payload was accepted: " + scenario)
    print("PASS current release assets and seven stale/changed/missing resource rejection cases; no installed data changed")


if __name__ == "__main__":
    main()
