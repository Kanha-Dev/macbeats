#!/usr/bin/env python3
"""Verify the exported source bundle, independently of the desktop repository."""
from pathlib import Path
import hashlib
import json

root = Path(__file__).resolve().parent.parent
manifest = json.loads((root / "TRANSFER-MANIFEST.json").read_text())
expected = {entry["path"]: entry for entry in manifest["files"]}
actual = {str(path.relative_to(root)) for path in root.rglob("*") if path.is_file()
          and str(path.relative_to(root)) != "TRANSFER-MANIFEST.json"
          and "Validation" not in path.relative_to(root).parts
          and "__pycache__" not in path.relative_to(root).parts
          and path.name != ".DS_Store"}
if set(expected) != actual:
    raise SystemExit(f"File set differs. Missing: {sorted(set(expected) - actual)}; extra: {sorted(actual - set(expected))}")
for relative, item in expected.items():
    path = root / relative
    if path.is_symlink() or path.stat().st_size != item["bytes"] or hashlib.sha256(path.read_bytes()).hexdigest() != item["sha256"]:
        raise SystemExit(f"Transfer mismatch: {relative}")
print(f"Transfer verified: {len(expected)} regular files; all SHA-256 hashes match.")
