#!/usr/bin/env python3
"""Stage the two complete Mac Beats projects without changing the source tree.

This tool copies source/dependencies and an optional selected Mac installer into
a new folder. The caller can inspect and build it before deciding to archive or
replace the original repository. Personal Library data is never read or copied.
"""
from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path
import re
import shutil
import stat
import subprocess
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parent.parent
EXCLUDED = {".build", "build", "dist", "Validation", "__pycache__", "xcuserdata", ".swiftpm", ".git"}
MAC_HELPERS = {
    "build-app.sh", "install-app.sh", "make-icon.swift", "stop-app.swift",
    "register-chrome-host.py", "prepare-chrome-extension.swift", "package-dmg.py", "package-dmg.sh",
    "generate-macos-project.py", "prepare-clean-transfer.py",
    "transfer-personal-data.py", "personal-data-assets.swift", "verify-theme-fonts.py", "vectorize-hinata.py",
}
MAC_DOCS = {"ARCHITECTURE.md", "VALIDATION.md", "CLEANUP.md", "RELEASING.md", "SHIP-READINESS.md"}


def digest(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def permitted(relative: Path) -> bool:
    # A curated personal backup may contain an image subfolder named "build"
    # or "dist". Those are user data, not generated project directories.
    if relative.parts[:1] == ("PersonalData",) or relative.parts[:2] == ("MacApp", "PersonalData"):
        return True
    return (not any(part in EXCLUDED for part in relative.parts)
            and relative.name != ".DS_Store" and relative.suffix != ".pyc")


def regular_files(folder: Path) -> list[Path]:
    if not folder.is_dir() or folder.is_symlink():
        raise ValueError(f"Required regular directory is missing: {folder}")
    result: list[Path] = []
    for path in sorted(folder.rglob("*")):
        if not permitted(path.relative_to(folder)):
            continue
        if path.is_symlink():
            raise ValueError(f"Unexpected symlink in transferable source: {path}")
        if path.is_file():
            result.append(path)
    return result


def copy_file(source: Path, destination: Path) -> None:
    if source.is_symlink() or not source.is_file():
        raise ValueError(f"Required regular file is missing: {source}")
    destination.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(source, destination)
    if source.stat().st_size != destination.stat().st_size or digest(source) != digest(destination):
        raise ValueError(f"Copy differs from the source: {source}")


def copy_tree(source: Path, destination: Path, *, exclude_generated: bool = True) -> None:
    files = regular_files(source) if exclude_generated else sorted(source.rglob("*"))
    for path in files:
        if path.is_symlink():
            raise ValueError(f"Unexpected symlink in transferable source: {path}")
        if not path.is_file():
            continue
        copy_file(path, destination / path.relative_to(source))


def write_manifest(folder: Path, *, mobile: bool) -> dict:
    records = [{"path": str(path.relative_to(folder)), "bytes": path.stat().st_size,
                "sha256": digest(path)} for path in regular_files(folder)
               if path.relative_to(folder) != Path("TRANSFER-MANIFEST.json")]
    document = {"schema": "MacBeatsMobileTransfer/v1" if mobile else "MacBeatsMacTransfer/v1",
                "product": "Mac Beats for iPhone and iPad" if mobile else "Mac Beats for macOS",
                "delivery": "complete source project and relative local dependencies",
                "includesPersonalLibraryData": not mobile and (folder / "PersonalData").is_dir(),
                "files": records}
    if mobile:
        document.update(iosCompiledOnSourceMac=False, physicalDeviceTestedOnSourceMac=False)
    (folder / "TRANSFER-MANIFEST.json").write_text(json.dumps(document, indent=2) + "\n")
    return document


def verify_manifest(folder: Path) -> int:
    document = json.loads((folder / "TRANSFER-MANIFEST.json").read_text())
    records = {entry["path"]: entry for entry in document["files"]}
    actual = {str(path.relative_to(folder)) for path in regular_files(folder)
              if path.relative_to(folder) != Path("TRANSFER-MANIFEST.json")}
    if set(records) != actual:
        raise ValueError(f"Transfer file set differs: {folder.name}")
    for relative, item in records.items():
        path = folder / relative
        if path.stat().st_size != item["bytes"] or digest(path) != item["sha256"]:
            raise ValueError(f"Transfer file differs: {folder.name}/{relative}")
    return len(records)


def make_zip(folder: Path) -> Path:
    archive = Path(str(folder) + ".zip")
    if archive.exists() or archive.is_symlink():
        raise ValueError(f"Archive already exists; preserve or move it before retrying: {archive}")
    files = regular_files(folder)
    with zipfile.ZipFile(archive, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as output:
        for path in files:
            info = zipfile.ZipInfo(str(Path(folder.name) / path.relative_to(folder)), date_time=(2026, 11, 6, 0, 0, 0))
            info.create_system = 3
            mode = 0o100755 if path.stat().st_mode & stat.S_IXUSR else 0o100644
            info.external_attr = mode << 16
            info.compress_type = zipfile.ZIP_DEFLATED
            output.writestr(info, path.read_bytes())
    with zipfile.ZipFile(archive) as bundle:
        expected = {str(Path(folder.name) / path.relative_to(folder)) for path in files}
        if len(bundle.namelist()) != len(expected) or set(bundle.namelist()) != expected or bundle.testzip():
            raise ValueError("ZIP member/CRC verification failed")
        for path in files:
            if bundle.read(str(Path(folder.name) / path.relative_to(folder))) != path.read_bytes():
                raise ValueError(f"ZIP readback differs: {path}")
    archive.with_suffix(".zip.sha256").write_text(f"{digest(archive)}  {archive.name}\n")
    return archive


def maintained_readme(source: Path, *, mac_guide: bool, installer: Path | None, personal: bool) -> str:
    """Keep the maintained guide; vary only the explicitly included payload."""
    text = source.read_text()
    text = text.split("\n## Included private migration backup\n", 1)[0].rstrip() + "\n"
    text = text.split("\n<!-- transfer-personal-data -->\n", 1)[0].rstrip() + "\n"
    if mac_guide:
        if installer is None:
            text = text.replace("Open the DMG in `Release/`, drag Mac Beats into Applications, and open Setup.",
                                "Build the app below, then install it with `zsh scripts/install-app.sh`.")
        if personal:
            text += "\n## Included private migration backup\n\n`PersonalData/` contains your explicitly exported preferences, lyric imports and custom images. Quit the app completely, then run `python3 scripts/transfer-personal-data.py --restore PersonalData` on the destination Mac. Setup permissions must be granted again. Keep this folder private when sharing the app.\n"
    else:
        lines = text.splitlines()
        lines = [line for line in lines if not line.startswith("Latest Mac build:")]
        if installer:
            lines.insert(1, "\nLatest Mac build: [Selected installer](MacApp/Release/" + installer.name + ").")
        text = "\n".join(lines).rstrip() + "\n"
        text += "\n<!-- transfer-personal-data -->\n" + (
            "A private migration backup was explicitly included in `MacApp/PersonalData/`. Restore it only on your own Mac and keep it private when sharing source.\n"
            if personal else "Personal Library data is not included in this transfer.\n")
    return text


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    default_source = ROOT.parent if ROOT.name == "MacApp" and (ROOT.parent / "iPhoneApp").is_dir() else ROOT
    parser.add_argument("--source", type=Path, default=default_source)
    parser.add_argument("--output", type=Path, required=True, help="New staging folder; never replaces an existing folder")
    parser.add_argument("--dmg", type=Path, help="Explicit Mac installer to include under MacApp/Release")
    parser.add_argument("--personal-data", type=Path, help="Explicit private migration backup to include under MacApp/PersonalData")
    parser.add_argument("--no-zip", action="store_true")
    parser.add_argument("--verify-only", action="store_true", help="Verify the two existing staged app manifests only")
    args = parser.parse_args()
    source = args.source.expanduser().resolve()
    destination = args.output.expanduser().absolute()
    if args.verify_only:
        print(json.dumps({name: verify_manifest(destination / name) for name in ["MacApp", "iPhoneApp"]}, indent=2))
        return
    if destination.exists() or destination.is_symlink() or destination == source or source in destination.parents:
        raise SystemExit("Choose a new staging folder outside the source tree. No source files are changed.")
    desktop = source / "MacApp" if (source / "MacApp").is_dir() else source
    mobile = source / "iPhoneApp" if (source / "iPhoneApp").is_dir() else source / "Mobile"
    projects = sorted(desktop.glob("*.xcodeproj"))
    if len(projects) != 1:
        raise SystemExit("Exactly one native Mac .xcodeproj is required before staging.")
    for required in [source / "README.md", desktop / "README.md", desktop / "Package.swift", mobile / "MacBeatsMobile.xcodeproj/project.pbxproj",
                     mobile / "TRANSFER-AND-TEST.md"]:
        if not required.is_file():
            raise SystemExit(f"Missing required source: {required}")
    installer = args.dmg.expanduser().resolve() if args.dmg else None
    personal = args.personal_data.expanduser().resolve() if args.personal_data else None
    if installer and (not installer.is_file() or installer.suffix.lower() != ".dmg"):
        raise SystemExit("--dmg must name the selected existing Mac installer.")
    if personal:
        subprocess.run(["python3", str(desktop / "scripts/transfer-personal-data.py"), "--verify", str(personal)], check=True)
    if not args.no_zip and Path(str(destination) + ".zip").exists():
        raise SystemExit("The destination ZIP already exists; keep or move it before retrying.")
    destination.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix=".MacBeatsCleanStage-", dir=destination.parent) as temporary:
        staged = Path(temporary) / destination.name
        mac = staged / "MacApp"
        phone = staged / "iPhoneApp"
        for name in ["Sources", "Resources", "Extension", "Tests"]:
            copy_tree(desktop / name, mac / name)
        copy_file(desktop / "Package.swift", mac / "Package.swift")
        copy_tree(projects[0], mac / projects[0].name)
        if (desktop / "Configuration").is_dir():
            copy_tree(desktop / "Configuration", mac / "Configuration")
        # Runtime build/package helpers and validation fixtures, not one-off
        # historical render/benchmark/research/report programs.
        scripts = desktop / "scripts"
        for path in sorted(scripts.iterdir()):
            is_native_test = path.name.startswith("test-") and not path.name.startswith("test-mobile")
            if path.is_file() and (path.name in MAC_HELPERS or is_native_test):
                copy_file(path, mac / "scripts" / path.name)
        for name in MAC_DOCS:
            path = desktop / "docs" / name
            if path.is_file():
                copy_file(path, mac / "docs" / name)
        # Keep original asset provenance and implementation notes with source.
        for name in ["assets", "design"]:
            path = desktop / "docs" / name
            if path.is_dir():
                copy_tree(path, mac / "docs" / name)
        # Keep compact, maintained release evidence alongside its documentation;
        # raw captures and compiler/test output still stay outside the transfer.
        for summary in sorted((desktop / "docs/validation").glob("mac-beats-*.json")):
            copy_file(summary, mac / "docs/validation" / summary.name)
        releases = list((desktop / "docs/releases").glob("mac-beats-*.md"))
        def release_version(path: Path):
            match = re.fullmatch(r"mac-beats-([0-9]+(?:\.[0-9]+)*)\.md", path.name)
            return tuple(int(v) for v in match.group(1).split(".")) if match else ()
        # Maintained notes are small and linked by docs and previous handoffs.
        # Keep their visual history; only the selected installer is copied below.
        for release in sorted(releases, key=release_version):
            if release_version(release):
                copy_file(release, mac / "docs/releases" / release.name)
        if installer:
            copy_file(installer, mac / "Release" / installer.name)
            checksum = installer.with_suffix(installer.suffix + ".sha256")
            if checksum.is_file():
                copy_file(checksum, mac / "Release" / checksum.name)
        if personal:
            copy_tree(personal, mac / "PersonalData", exclude_generated=False)
            subprocess.run(["python3", str(mac / "scripts/transfer-personal-data.py"), "--verify", str(mac / "PersonalData")], check=True)
        copy_tree(mobile, phone)
        # The standalone guide has no dependency on the desktop repository.
        copy_file(mobile / "TRANSFER-AND-TEST.md", phone / "README.md")
        for manifest in [mac / "TRANSFER-MANIFEST.json", phone / "TRANSFER-MANIFEST.json"]:
            if manifest.exists():
                manifest.unlink()  # A copied generated manifest is replaced below.
        (mac / "README.md").write_text(maintained_readme(desktop / "README.md", mac_guide=True, installer=installer, personal=bool(personal)))
        (staged / "README.md").write_text(maintained_readme(source / "README.md", mac_guide=False, installer=installer, personal=bool(personal)))
        write_manifest(mac, mobile=False)
        write_manifest(phone, mobile=True)
        counts = {name: verify_manifest(staged / name) for name in ["MacApp", "iPhoneApp"]}
        # Uses the actual copied project, not an original-tree dependency.
        subprocess.run(["python3", str(mac / projects[0].name / "Configuration/check-project.py")], cwd=mac, check=True)
        subprocess.run(["python3", str(phone / "Tools/check-project.py")], cwd=staged, check=True)
        subprocess.run(["python3", str(phone / "Tools/verify-transfer.py")], cwd=staged, check=True)
        counts = {name: verify_manifest(staged / name) for name in ["MacApp", "iPhoneApp"]}
        shutil.move(str(staged), str(destination))
    archive = None if args.no_zip else make_zip(destination)
    files = regular_files(destination)
    print(json.dumps({"folder": str(destination), "zip": str(archive) if archive else None,
                      "zipBytes": archive.stat().st_size if archive else None,
                      "files": len(files), "logicalBytes": sum(path.stat().st_size for path in files),
                      "appPayloadFiles": counts, "originalTreeChanged": False,
                      "personalDataCopied": bool(personal),
                      "verification": "source/copy SHA-256, copied project checks and app manifests" +
                          (", exact ZIP membership, CRC and byte readback" if archive else "; ZIP not created (--no-zip)")}, indent=2))


if __name__ == "__main__":
    main()
