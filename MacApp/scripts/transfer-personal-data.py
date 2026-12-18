#!/usr/bin/env python3
"""Explicitly export, verify or restore only Mac Beats preferences/imports/images.

No browser profile, account token, TCC grant, playback snapshot, cache or audio is
copied. Import/restore never stops the app; quit it completely first. Tests use
temporary homes and injected preference/process adapters, not real user data.
"""
from __future__ import annotations

import argparse
import base64
from datetime import datetime, timezone
import hashlib
import json
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import tempfile
import uuid

DOMAIN = "local.verciclone.app"
SCHEMA = "MacBeatsPersonalData/v1"
HELPER = Path(__file__).with_name("personal-data-assets.swift")
RESET = {"audioReactive", "allMusicAppsAudioConsent", "macBeatsOnboardingComplete"}
SENSITIVE = re.compile(r"password|clientsecret|accesstoken|refreshtoken|authorizationtoken|credential|cookie", re.I)


def sha(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def within(root: Path, relative: str) -> Path:
    part = Path(relative)
    if part.is_absolute() or not part.parts or any(p in {"..", "."} for p in part.parts):
        raise ValueError("An invalid relative path was found in the personal backup.")
    result = root / part
    if root.resolve() not in result.resolve().parents:
        raise ValueError("A backup path escapes the selected folder.")
    for prefix in [result, *result.parents]:
        if prefix == root.parent:
            break
        if prefix.is_symlink():
            raise ValueError("Symlinks are not accepted in a personal backup.")
    return result


def copy(source: Path, destination: Path) -> None:
    if source.is_symlink() or not source.is_file():
        raise ValueError("Only regular files can be migrated.")
    destination.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(source, destination)
    if sha(source) != sha(destination):
        raise ValueError("A migrated file did not match its source.")


def own_files(folder: Path) -> list[Path]:
    if not folder.exists():
        return []
    if not folder.is_dir() or folder.is_symlink():
        raise ValueError("A data directory is not a regular folder.")
    files = []
    for path in sorted(folder.rglob("*")):
        if path.is_symlink():
            raise ValueError("Symlinked imports or backup files must be handled separately.")
        if path.is_file() and path.name != ".DS_Store":
            files.append(path)
    return files


def read_preferences() -> dict:
    command = subprocess.run(["/usr/bin/defaults", "export", DOMAIN, "-"], capture_output=True)
    if command.returncode:
        if b"does not exist" in command.stderr or b"does not exist" in command.stdout:
            return {}
        raise ValueError("Mac Beats preferences could not be read; no data was changed.")
    values = plistlib.loads(command.stdout)
    if not isinstance(values, dict):
        raise ValueError("Unexpected app preferences format.")
    return values


def write_preferences(values: dict) -> None:
    with tempfile.NamedTemporaryFile(suffix=".plist") as file:
        file.write(plistlib.dumps(values, fmt=plistlib.FMT_XML)); file.flush()
        subprocess.run(["/usr/bin/defaults", "import", DOMAIN, file.name], check=True, capture_output=True)
    if read_preferences() != values:
        raise ValueError("Imported preferences could not be confirmed. Your pre-import backup was retained.")


def app_running() -> bool:
    result = subprocess.run(["/usr/bin/pgrep", "-x", "VerciClone"], capture_output=True)
    if result.returncode not in (0, 1):
        raise ValueError("Could not check whether Mac Beats is running; restore was not started.")
    return result.returncode == 0


def filtered_preferences(values: dict) -> tuple[dict, list[str]]:
    dropped: list[str] = []
    def clean(value, prefix=""):
        if isinstance(value, dict):
            out = {}
            for key, item in value.items():
                path = f"{prefix}.{key}" if prefix else key
                if SENSITIVE.search(re.sub(r"[^a-zA-Z]", "", key)):
                    dropped.append(path)
                else:
                    out[key] = clean(item, path)
            return out
        if isinstance(value, list):
            return [clean(item, prefix) for item in value]
        return value
    return clean(values), dropped


def folders_from(values: dict) -> list[dict]:
    raw = values.get("lyricModeImageFolders", b"[]")
    if not isinstance(raw, bytes) or len(raw) > 262_144:
        raise ValueError("Wallpaper folder preferences are malformed.")
    entries = json.loads(raw)
    if not isinstance(entries, list) or len(entries) > 32 or not all(isinstance(v, dict) for v in entries):
        raise ValueError("Wallpaper folder preferences are malformed.")
    if any(item.get("styleCategories") is not None and
           (not isinstance(item["styleCategories"], list) or len(item["styleCategories"]) > 64 or
            not all(isinstance(v, str) and len(v) <= 256 for v in item["styleCategories"])) for item in entries):
        raise ValueError("Wallpaper folder categories are malformed.")
    return entries


def display_profiles_from(values: dict) -> dict:
    raw = values.get("displayLyricModeProfiles", b"{}")
    if not isinstance(raw, bytes) or len(raw) > 2_097_152:
        raise ValueError("Display wallpaper preferences are malformed.")
    profiles = json.loads(raw)
    if not isinstance(profiles, dict) or len(profiles) > 64 or not all(
        isinstance(k, str) and 0 < len(k) <= 256 and isinstance(v, dict) for k,v in profiles.items()
    ):
        raise ValueError("Display wallpaper preferences are malformed.")
    return profiles


def shared_display_profile_from(values: dict) -> dict | None:
    raw = values.get("sharedDisplayLyricModeProfile")
    if raw is None:
        return None
    if not isinstance(raw, bytes) or len(raw) > 524_288:
        raise ValueError("Shared display wallpaper preferences are malformed.")
    profile = json.loads(raw)
    if not isinstance(profile, dict):
        raise ValueError("Shared display wallpaper preferences are malformed.")
    return profile


def category_images_from(values: dict) -> list[dict]:
    raw = values.get("categorizedWallpaperImages", b"[]")
    if not isinstance(raw, bytes) or len(raw) > 4_194_304:
        raise ValueError("Categorized wallpaper preferences are malformed.")
    entries = json.loads(raw)
    if not isinstance(entries, list) or len(entries) > 204 or not all(
        isinstance(v, dict) and isinstance(v.get("category"), str) and 0 < len(v["category"]) <= 256
        and isinstance(v.get("path"), str) and 0 < len(v["path"]) <= 8192 for v in entries
    ):
        raise ValueError("Categorized wallpaper preferences are malformed.")
    return entries


def style_wallpapers_from(values: dict) -> dict:
    raw = values.get("styleWallpaperSelections", b"{}")
    if not isinstance(raw, bytes) or len(raw) > 4_194_304:
        raise ValueError("Style wallpaper preferences are malformed.")
    entries = json.loads(raw)
    if not isinstance(entries, dict) or len(entries) > 64 or not all(
        isinstance(k, str) and 0 < len(k) <= 256 and isinstance(v, dict)
        and isinstance(v.get("imagePath", ""), str) and len(v.get("imagePath", "")) <= 8192 for k, v in entries.items()
    ):
        raise ValueError("Style wallpaper preferences are malformed.")
    return entries


def inspect_assets(values: dict) -> tuple[list[dict], list[dict]]:
    folders = folders_from(values)
    requests = [{"id": f"folder-{index:02d}", "path": item.get("path", ""),
                 "bookmark": item.get("bookmark"), "folder": True} for index, item in enumerate(folders)]
    selected = values.get("lyricModeWallpaperPath", "")
    if selected:
        bookmark = values.get("lyricModeWallpaperBookmark")
        requests.append({"id": "selected", "path": selected,
                         "bookmark": base64.b64encode(bookmark).decode() if isinstance(bookmark, bytes) else None,
                         "folder": False})
    for index, (_, profile) in enumerate(sorted(display_profiles_from(values).items())):
        if profile.get("customImagePath"):
            requests.append({"id": f"display-{index:02d}", "path": profile["customImagePath"],
                             "bookmark": profile.get("customImageBookmark"), "folder": False})
    shared = shared_display_profile_from(values)
    if shared and shared.get("customImagePath"):
        requests.append({"id": "shared-display", "path": shared["customImagePath"],
                         "bookmark": shared.get("customImageBookmark"), "folder": False})
    for index, image in enumerate(category_images_from(values)):
        requests.append({"id": f"category-{index:03d}", "path": image["path"],
                         "bookmark": image.get("bookmark"), "folder": False})
    for index, (_, selection) in enumerate(sorted(style_wallpapers_from(values).items())):
        if selection.get("imagePath"):
            requests.append({"id": f"style-{index:02d}", "path": selection["imagePath"],
                             "bookmark": selection.get("bookmark"), "folder": False})
    inspected = []
    # Keep the native helper's existing bounds per call while supporting the
    # app's 32 folders plus its category and multi-display image collections.
    batches = []; batch = []; folder_count = 0; image_count = 0
    for request in requests:
        is_folder = request["folder"]
        if len(batch) >= 78 or (is_folder and folder_count >= 12) or (not is_folder and image_count >= 66):
            batches.append(batch); batch = []; folder_count = 0; image_count = 0
        batch.append(request)
        folder_count += int(is_folder); image_count += int(not is_folder)
    if batch:
        batches.append(batch)
    for batch in batches:
        result = subprocess.run(["/usr/bin/swift", str(HELPER)], input=json.dumps(batch).encode(), capture_output=True)
        if result.returncode:
            raise ValueError("Wallpaper inspection failed; install Apple Command Line Tools before exporting custom images.")
        results = json.loads(result.stdout)
        if not isinstance(results, list) or len(results) != len(batch) or [v.get("id") for v in results] != [v["id"] for v in batch]:
            raise ValueError("Invalid wallpaper inspection response.")
        inspected.extend(results)
    return folders, inspected


def verify(folder: Path) -> dict:
    if folder.is_symlink() or not folder.is_dir():
        raise ValueError("Select a regular personal-backup folder.")
    manifest = json.loads((folder / "MANIFEST.json").read_text())
    if manifest.get("schema") != SCHEMA or manifest.get("domain") != DOMAIN:
        raise ValueError("This is not a Mac Beats personal backup.")
    records = manifest.get("files")
    if not isinstance(records, list):
        raise ValueError("The backup file manifest is invalid.")
    expected = set()
    for item in records:
        relative = item["path"]
        if relative in expected:
            raise ValueError("Duplicate backup file path.")
        expected.add(relative)
        path = within(folder, relative)
        if not path.is_file() or path.stat().st_size != item["bytes"] or sha(path) != item["sha256"]:
            raise ValueError("A personal-backup file is missing or has changed.")
    actual = {str(path.relative_to(folder)) for path in own_files(folder)
              if path.relative_to(folder) != Path("MANIFEST.json")}
    if expected != actual or "Preferences.plist" not in expected:
        raise ValueError("The personal-backup file set differs from its manifest.")
    for item in manifest.get("wallpaperFolders", []):
        relative = item.get("backupRelativePath")
        if not isinstance(relative, str) or not relative.startswith("Wallpapers/"):
            raise ValueError("A wallpaper mapping has an invalid path.")
        mapped = within(folder, relative)
        if item.get("imageCount", 0) > 0 and not mapped.is_dir():
            raise ValueError("A wallpaper folder mapping is missing.")
    selected = manifest.get("selectedWallpaper")
    if selected and (not selected["backupRelativePath"].startswith("Wallpapers/") or selected["backupRelativePath"] not in expected):
        raise ValueError("The selected wallpaper mapping is missing.")
    preferences = plistlib.loads((folder / "Preferences.plist").read_bytes())
    profiles = display_profiles_from(preferences)
    seen_displays = set()
    for item in manifest.get("displayWallpapers", []):
        display = item.get("displayID")
        relative = item.get("backupRelativePath", "")
        if display not in profiles or display in seen_displays or not relative.startswith("Wallpapers/") or relative not in expected:
            raise ValueError("A display wallpaper mapping is invalid or missing.")
        within(folder, relative); seen_displays.add(display)
    required_displays = {key for key, profile in profiles.items()
                         if profile.get("wallpaper") == "Custom image" and profile.get("customImagePath")}
    if not required_displays.issubset(seen_displays):
        raise ValueError("A display wallpaper mapping is invalid or missing.")
    shared = shared_display_profile_from(preferences)
    mapping = manifest.get("sharedDisplayWallpaper")
    if mapping is not None:
        relative = mapping.get("backupRelativePath", "") if isinstance(mapping, dict) else ""
        if shared is None or not isinstance(relative, str) or not relative.startswith("Wallpapers/") or relative not in expected:
            raise ValueError("The shared display wallpaper mapping is invalid or missing.")
        within(folder, relative)
    elif shared and shared.get("wallpaper") == "Custom image" and shared.get("customImagePath"):
        raise ValueError("The shared display wallpaper mapping is invalid or missing.")
    categories = category_images_from(preferences)
    choices = style_wallpapers_from(preferences)
    for name, identities, required in [
        ("categorizedWallpapers", set(range(len(categories))), set(range(len(categories)))),
        ("styleWallpapers", set(choices), {key for key, value in choices.items() if value.get("wallpaper") == "Custom image" and value.get("imagePath")}),
    ]:
        seen = set()
        records = manifest.get(name, [])
        if not isinstance(records, list) or len(records) > len(identities):
            raise ValueError("A category wallpaper mapping is invalid or missing.")
        for item in records:
            if not isinstance(item, dict):
                raise ValueError("A category wallpaper mapping is invalid or missing.")
            identity = item.get("index") if name == "categorizedWallpapers" else item.get("style")
            if (name == "categorizedWallpapers" and type(identity) is not int) or (name == "styleWallpapers" and not isinstance(identity, str)):
                raise ValueError("A category wallpaper mapping is invalid or missing.")
            relative = item.get("backupRelativePath", "")
            if identity not in identities or identity in seen or not isinstance(relative, str) or not relative.startswith("Wallpapers/") or relative not in expected:
                raise ValueError("A category wallpaper mapping is invalid or missing.")
            within(folder, relative); seen.add(identity)
        if not required.issubset(seen):
            raise ValueError("A category wallpaper mapping is invalid or missing.")
    return manifest


def export_data(destination: Path, values: dict, support: Path, *, maximum_image_bytes=2 * 1024**3,
                inspector=inspect_assets) -> dict:
    if destination.exists() or destination.is_symlink():
        raise ValueError("Choose a new export folder. Existing files are never replaced.")
    preferences, dropped = filtered_preferences(values)
    folders, inspected = inspector(preferences)
    warnings = []
    display_profiles = sorted(display_profiles_from(preferences).items())
    shared_profile = shared_display_profile_from(preferences)
    style_choices = sorted(style_wallpapers_from(preferences).items())
    for result in inspected:
        if not result["available"]:
            # A remembered, unselected custom file may have been removed. It
            # does not block migrating the active built-in wallpaper.
            inactive_display = result["id"].startswith("display-") and display_profiles[int(result["id"].split("-")[-1])][1].get("wallpaper") != "Custom image"
            inactive_shared = result["id"] == "shared-display" and shared_profile and shared_profile.get("wallpaper") != "Custom image"
            inactive_style = result["id"].startswith("style-") and style_choices[int(result["id"].split("-")[-1])][1].get("wallpaper") != "Custom image"
            if (result["id"] == "selected" and preferences.get("lyricModeWallpaper") not in {"custom", "Custom image"}) or inactive_display or inactive_shared or inactive_style:
                warnings.append("A previously selected, inactive custom image was unavailable.")
            else:
                raise ValueError("A configured custom wallpaper is unavailable. Reconnect it or remove it in the app before exporting.")
        if result["limited"]:
            raise ValueError("A wallpaper folder exceeds the app's bounded scan (300 images/2000 entries/four levels). Use smaller configured folders before a complete export.")
    destination.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix=".MacBeatsData-", dir=destination.parent) as temporary:
        staged = Path(temporary) / destination.name
        staged.mkdir()
        (staged / "Preferences.plist").write_bytes(plistlib.dumps(preferences, fmt=plistlib.FMT_BINARY))
        imported = own_files(support / "Overrides")
        if len(imported) > 4096 or sum(p.stat().st_size for p in imported) > 256 * 1024**2:
            raise ValueError("The lyric import backup exceeds the 256 MB/4096-file safety bound.")
        for path in imported:
            copy(path, staged / "Overrides" / path.relative_to(support / "Overrides"))
        by_original = {}; mappings = []; selected = None; display_mappings = []; shared_mapping = None; image_bytes = 0
        category_mappings = []; style_mappings = []
        # Folder copies come first so an active file inside one is not duplicated.
        for result in sorted(inspected, key=lambda r: not r["id"].startswith("folder-")):
            if not result["available"]:
                continue
            folder_id = result["id"]
            backup_base = f"Wallpapers/{folder_id}"
            if folder_id.startswith("folder-"):
                original = folders[int(folder_id.split("-")[-1])]
                (staged / backup_base).mkdir(parents=True, exist_ok=True)
                mappings.append({"index": int(folder_id.split("-")[-1]), "id": original.get("id", str(uuid.uuid4())),
                                 "name": original.get("name", "Wallpapers"), "backupRelativePath": backup_base,
                                 "imageCount": len(result["images"]),
                                 **({"styleCategories": original["styleCategories"]} if "styleCategories" in original else {})})
            for item in result["images"]:
                original = Path(item["path"])
                relative = by_original.get(str(original))
                if relative is None or folder_id.startswith("folder-"):
                    relative = str(Path(backup_base) / item["relative"])
                    target = within(staged, relative)
                    image_bytes += original.stat().st_size
                    if image_bytes > maximum_image_bytes:
                        raise ValueError("Configured custom wallpapers exceed the export byte limit; no partial export was published.")
                    copy(original, target)
                    by_original.setdefault(str(original), relative)
                if folder_id == "selected":
                    selected = {"backupRelativePath": relative}
                elif folder_id.startswith("display-"):
                    display_mappings.append({"displayID":display_profiles[int(folder_id.split("-")[-1])][0],"backupRelativePath":relative})
                elif folder_id == "shared-display":
                    shared_mapping = {"backupRelativePath": relative}
                elif folder_id.startswith("category-"):
                    category_mappings.append({"index": int(folder_id.split("-")[-1]), "backupRelativePath": relative})
                elif folder_id.startswith("style-"):
                    style_mappings.append({"style": style_choices[int(folder_id.split("-")[-1])][0], "backupRelativePath": relative})
        (staged / "README.md").write_text("""# Private Mac Beats settings and images

This private backup contains app preferences, imported lyrics and explicitly
configured custom wallpaper images. It does not contain Chrome profiles, login
tokens, permission grants, playback snapshots, audio or lyric caches.

On the destination Mac install Mac Beats, then quit it completely. From MacApp:

```sh
python3 scripts/transfer-personal-data.py --verify PersonalData
python3 scripts/transfer-personal-data.py --restore PersonalData
```

Restore keeps a timestamped backup of the target's previous preferences and
imports, merges incoming imports and copies images into a new app-owned folder.
It rebases image paths, removes old relocation bookmarks and resets permission
opt-in flags. Open Setup afterward and grant permissions again. The original
backup is not edited. Keep this folder private when sharing the source app.
""")
        files = [{"path": str(p.relative_to(staged)), "bytes": p.stat().st_size, "sha256": sha(p)}
                 for p in own_files(staged)]
        document = {"schema": SCHEMA, "domain": DOMAIN, "files": files,
                    "wallpaperFolders": mappings, "selectedWallpaper": selected, "displayWallpapers": display_mappings,
                    "sharedDisplayWallpaper": shared_mapping,
                    "categorizedWallpapers": category_mappings, "styleWallpapers": style_mappings,
                    "lyricImportFiles": len(imported), "customImageFiles": len(by_original),
                    "customImageBytes": image_bytes, "excludedSensitivePreferenceKeys": dropped,
                    "warnings": warnings,
                    "permissionsTransferred": False, "originalDataChanged": False}
        (staged / "MANIFEST.json").write_text(json.dumps(document, indent=2) + "\n")
        verify(staged)
        shutil.move(str(staged), str(destination))
    return document


def restore_data(backup: Path, home: Path, *, read=read_preferences, write=write_preferences,
                 running=app_running) -> dict:
    document = verify(backup)
    if running():
        raise ValueError("Quit Mac Beats completely before restoring. No data was changed.")
    support = home / "Library/Application Support/VerciClone"
    if support.is_symlink():
        raise ValueError("The app-support destination is a symlink; no data was changed.")
    old = read()
    incoming = plistlib.loads((backup / "Preferences.plist").read_bytes())
    if not isinstance(incoming, dict):
        raise ValueError("The preference payload is invalid.")
    incoming, _ = filtered_preferences(incoming)
    stamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ") + "-" + uuid.uuid4().hex[:8]
    previous = support / "Migration Backups" / stamp
    previous.mkdir(parents=True, exist_ok=False)
    (previous / "Preferences.plist").write_bytes(plistlib.dumps(old, fmt=plistlib.FMT_BINARY))
    originals = own_files(support / "Overrides")
    for path in originals:
        copy(path, previous / "Overrides" / path.relative_to(support / "Overrides"))
    restored_images = support / "Wallpapers" / ("Migrated-" + stamp)
    (previous / "RESTORE-NOTES.txt").write_text("Previous app preferences and lyric imports, saved before migration. Original external wallpaper folders were not modified. Permissions were not copied.\n")
    # Validate every destination before copying or importing preferences.
    image_records = [item for item in document["files"] if item["path"].startswith("Wallpapers/")]
    import_records = [item for item in document["files"] if item["path"].startswith("Overrides/")]
    for item in image_records:
        within(restored_images, item["path"][len("Wallpapers/"):])
    for item in import_records:
        within(support / "Overrides", item["path"][len("Overrides/"):])
    for item in image_records:
        copy(within(backup, item["path"]), within(restored_images, item["path"][len("Wallpapers/"):]))
    for item in import_records:
        copy(within(backup, item["path"]), within(support / "Overrides", item["path"][len("Overrides/"):]))
    new_folders = []
    for item in document.get("wallpaperFolders", []):
        path = within(restored_images, item["backupRelativePath"][len("Wallpapers/"):])
        path.mkdir(parents=True, exist_ok=True)
        new_folders.append({"id": item["id"], "name": item["name"], "path": str(path),
                            **({"styleCategories": item["styleCategories"]} if "styleCategories" in item else {})})
    incoming["lyricModeImageFolders"] = json.dumps(new_folders, separators=(",", ":")).encode()
    incoming.pop("lyricModeWallpaperBookmark", None)
    selected = document.get("selectedWallpaper")
    if selected:
        incoming["lyricModeWallpaperPath"] = str(within(restored_images, selected["backupRelativePath"][len("Wallpapers/"):]))
    else:
        incoming["lyricModeWallpaperPath"] = ""
        if incoming.get("lyricModeWallpaper") in {"custom", "Custom image"}:
            incoming["lyricModeWallpaper"] = "Charcoal"
    profiles = display_profiles_from(incoming)
    mappings = {item["displayID"]:item["backupRelativePath"] for item in document.get("displayWallpapers", [])}
    for display_id, profile in profiles.items():
        profile.pop("customImageBookmark", None)
        relative = mappings.get(display_id)
        profile["customImagePath"] = str(within(restored_images, relative[len("Wallpapers/"):])) if relative else ""
        if not relative and profile.get("wallpaper") == "Custom image":
            profile["wallpaper"] = "Charcoal"
    if "displayLyricModeProfiles" in incoming:
        incoming["displayLyricModeProfiles"] = json.dumps(profiles,separators=(",", ":")).encode()
    shared = shared_display_profile_from(incoming)
    if shared is not None:
        shared.pop("customImageBookmark", None)
        mapping = document.get("sharedDisplayWallpaper")
        relative = mapping["backupRelativePath"] if mapping else None
        shared["customImagePath"] = str(within(restored_images, relative[len("Wallpapers/"):])) if relative else ""
        if not relative and shared.get("wallpaper") == "Custom image":
            shared["wallpaper"] = "Charcoal"
        incoming["sharedDisplayLyricModeProfile"] = json.dumps(shared, separators=(",", ":")).encode()
    categories = category_images_from(incoming)
    category_mappings = {item["index"]: item["backupRelativePath"] for item in document.get("categorizedWallpapers", [])}
    for index, image in enumerate(categories):
        image.pop("bookmark", None)
        image["path"] = str(within(restored_images, category_mappings[index][len("Wallpapers/"):]))
    if "categorizedWallpaperImages" in incoming:
        incoming["categorizedWallpaperImages"] = json.dumps(categories, separators=(",", ":")).encode()
    choices = style_wallpapers_from(incoming)
    style_mappings = {item["style"]: item["backupRelativePath"] for item in document.get("styleWallpapers", [])}
    for style, selection in choices.items():
        selection.pop("bookmark", None)
        relative = style_mappings.get(style)
        selection["imagePath"] = str(within(restored_images, relative[len("Wallpapers/"):])) if relative else ""
        if not relative and selection.get("wallpaper") == "Custom image":
            selection["wallpaper"] = "Charcoal"
    if "styleWallpaperSelections" in incoming:
        incoming["styleWallpaperSelections"] = json.dumps(choices, separators=(",", ":")).encode()
    for key in RESET:
        incoming[key] = False
    # Hardware IDs from another Mac must not silently disable all its displays.
    # Keep them in the source/previous backup, but re-evaluate routing on launch.
    for key in ["desktopDisplaySelection", "lockDisplaySelection", "lightsDisplaySelection", "disabledDisplays"]:
        incoming.pop(key, None)
    if running():
        raise ValueError(f"Mac Beats started during restore. Preferences were not changed; previous data backup: {previous}")
    write(incoming)
    return {"previousDataBackup": str(previous), "wallpaperFolder": str(restored_images),
            "restoredImportFiles": len(import_records), "restoredImageFiles": len(image_records),
            "permissionOptInsReset": sorted(RESET), "systemPermissionsTransferred": False}


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    actions = parser.add_mutually_exclusive_group(required=True)
    actions.add_argument("--export", type=Path, dest="export_folder")
    actions.add_argument("--verify", type=Path, dest="verify_folder")
    actions.add_argument("--restore", type=Path, dest="restore_folder")
    args = parser.parse_args()
    try:
        if args.export_folder:
            result = export_data(args.export_folder.expanduser().absolute(), read_preferences(),
                                 Path.home() / "Library/Application Support/VerciClone")
            print(json.dumps({"result": "exported", "folder": str(args.export_folder),
                              "lyricImportFiles": result["lyricImportFiles"], "customImageFiles": result["customImageFiles"],
                              "warnings": result["warnings"], "originalDataChanged": False}, indent=2))
        elif args.verify_folder:
            result = verify(args.verify_folder.expanduser().absolute())
            print(json.dumps({"result": "verified", "files": len(result["files"]), "permissionsTransferred": False}, indent=2))
        else:
            print(json.dumps(restore_data(args.restore_folder.expanduser().absolute(), Path.home()), indent=2))
    except (ValueError, OSError, subprocess.SubprocessError, json.JSONDecodeError, plistlib.InvalidFileException) as error:
        parser.exit(1, f"Mac Beats personal migration: {error}\n")


if __name__ == "__main__":
    main()
