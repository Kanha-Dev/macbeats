#!/usr/bin/env python3
"""Check or register only Mac Beats' existing Chrome native-host identity."""
import argparse
import json
import os
import tempfile
from pathlib import Path

HOST_NAME = "com.local.verciclone.bridge"
EXTENSION_ID = "mhicnpeinomfdcbmljepdiombjlgadgh"
ALLOWED_ORIGINS = [f"chrome-extension://{EXTENSION_ID}/"]


class RegistrationError(ValueError):
    pass


def check_registration(folder: Path) -> None:
    """Read-only preflight: do not create folders or replace unknown files."""
    if folder.exists() and not folder.is_dir():
        raise RegistrationError("Chrome's native-host folder is not a directory; its files were kept.")
    path = folder / f"{HOST_NAME}.json"
    if not path.exists() and not path.is_symlink():
        return
    try:
        previous = json.loads(path.read_bytes())
    except (OSError, ValueError) as error:
        raise RegistrationError("The existing Chrome bridge registration could not be verified; it was kept.") from error
    if not isinstance(previous, dict) or previous.get("name") != HOST_NAME or previous.get("allowed_origins") != ALLOWED_ORIGINS:
        raise RegistrationError("Another app owns this Chrome bridge registration; its files were kept.")


def register(app: Path, folder: Path) -> None:
    # Repeat the ownership check at publication, in addition to the installer's
    # preflight before it stops or copies anything.
    check_registration(folder)
    manifest = {
        "name": HOST_NAME,
        "description": "Mac Beats music playback bridge",
        "path": str(app / "Contents/MacOS/VerciBridge"),
        "type": "stdio",
        "allowed_origins": ALLOWED_ORIGINS,
    }
    folder.mkdir(parents=True, exist_ok=True)
    descriptor, temporary = tempfile.mkstemp(prefix=f".{HOST_NAME}.", suffix=".tmp", dir=folder)
    try:
        with os.fdopen(descriptor, "w", encoding="utf-8") as stream:
            stream.write(json.dumps(manifest, indent=2, ensure_ascii=False) + "\n")
        os.replace(temporary, folder / f"{HOST_NAME}.json")
    finally:
        if os.path.lexists(temporary):
            os.unlink(temporary)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode", choices=["check", "write"])
    parser.add_argument("app", type=Path)
    parser.add_argument("host_folder", type=Path)
    arguments = parser.parse_args()
    try:
        if arguments.mode == "check":
            check_registration(arguments.host_folder)
        else:
            register(arguments.app, arguments.host_folder)
    except (RegistrationError, OSError) as error:
        parser.exit(1, f"Mac Beats Chrome setup: {error}\n")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
