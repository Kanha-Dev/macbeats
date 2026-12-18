#!/usr/bin/env python3
"""Verify the complete app-local font payload and redistribution notices."""
import hashlib
import json
from pathlib import Path
import sys

FONT_FILES = {"Teko-Variable.ttf", "DelaGothicOne-Regular.ttf", "ReggaeOne-Regular.ttf"}
NOTICES = {"Teko-OFL.txt", "DelaGothicOne-OFL.txt", "ReggaeOne-OFL.txt"}


def verify(folder):
    folder = Path(folder)
    names = {p.name for p in folder.iterdir()}
    if names != FONT_FILES | NOTICES | {"SOURCES.json"}:
        raise ValueError("Theme font payload must contain exactly three fonts, three notices and SOURCES.json")
    document = json.loads((folder / "SOURCES.json").read_text())
    if document.get("officialFranchiseFonts") is not False:
        raise ValueError("Theme display faces must be labeled as licensed alternatives")
    rows = document["files"]
    if len(rows) != 6 or {row["file"] for row in rows} != FONT_FILES | NOTICES:
        raise ValueError("Theme font source manifest does not match the complete payload")
    for row in rows:
        path = folder / row["file"]
        if path.is_symlink() or not path.is_file():
            raise ValueError("Font resources must be local regular files")
        data = path.read_bytes()
        if len(data) != row["bytes"] or hashlib.sha256(data).hexdigest() != row["sha256"]:
            raise ValueError("Theme font hash differs: " + path.name)
        if path.name in NOTICES and "SIL OPEN FONT LICENSE" not in data.decode().upper():
            raise ValueError("Missing font redistribution license: " + path.name)
    return len(rows)


if __name__ == "__main__":
    folder = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).resolve().parent.parent / "Resources/ThemeFonts"
    print(f"Theme fonts: {verify(folder)} font/license hashes verified")
