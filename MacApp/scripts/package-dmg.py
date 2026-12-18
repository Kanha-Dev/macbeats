#!/usr/bin/env python3
"""Package the existing release bundle without changing the installed application."""

import argparse
import hashlib
import html
import json
import os
from pathlib import Path
import plistlib
import shutil
import struct
import subprocess
import sys
import tempfile
from datetime import datetime, timezone


ROOT = Path(__file__).resolve().parent.parent
REPORT_DIR = ROOT / "build/distribution"


def run(*args, capture=False, check=True):
    return subprocess.run([str(x) for x in args], check=check,
                          stdout=subprocess.PIPE if capture else None,
                          stderr=subprocess.PIPE if capture else None)


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def manifest(root):
    result = {}
    for path in sorted(root.rglob("*")):
        name = str(path.relative_to(root))
        if path.is_symlink():
            result[name] = {"symlink": os.readlink(path)}
        elif path.is_file():
            result[name] = {"bytes": path.stat().st_size, "sha256": sha(path)}
    return result


def size(root):
    files = [p for p in root.rglob("*") if p.is_file() and not p.is_symlink()]
    return {"logical_bytes": sum(p.stat().st_size for p in files),
            "allocated_bytes": sum(p.stat().st_blocks * 512 for p in root.rglob("*")),
            "file_count": len(files)}


def architectures(binary):
    return run("lipo", "-archs", binary, capture=True).stdout.decode().split()


def thin_sections(binary, arch):
    """Hash executable/data sections independently of the regenerated code signature."""
    with tempfile.TemporaryDirectory(prefix="macbeats-thin-") as tmp:
        if len(architectures(binary)) == 1:
            data = binary.read_bytes()
        else:
            thin = Path(tmp) / "binary"
            run("lipo", binary, "-thin", arch, "-output", thin, capture=True)
            data = thin.read_bytes()
        if data[:4] != b"\xcf\xfa\xed\xfe":
            raise RuntimeError("Expected a little-endian 64-bit Mach-O")
        ncmds = struct.unpack_from("<I", data, 16)[0]
        cursor = 32
        result = {}
        for _ in range(ncmds):
            command, command_size = struct.unpack_from("<II", data, cursor)
            if command == 0x19:  # LC_SEGMENT_64
                nsects = struct.unpack_from("<I", data, cursor + 64)[0]
                for number in range(nsects):
                    section = cursor + 72 + number * 80
                    section_name = data[section:section + 16].split(b"\0")[0].decode()
                    segment_name = data[section + 16:section + 32].split(b"\0")[0].decode()
                    section_size = struct.unpack_from("<Q", data, section + 40)[0]
                    offset = struct.unpack_from("<I", data, section + 48)[0]
                    flags = struct.unpack_from("<I", data, section + 64)[0]
                    # Zero-fill sections have no stored bytes; their extent is still recorded.
                    zerofill = (flags & 0xff) in (1, 12, 18)
                    section_data = b"" if zerofill else data[offset:offset + section_size]
                    result[f"{segment_name},{section_name}"] = {
                        "bytes": section_size,
                        "sha256": hashlib.sha256(section_data).hexdigest(),
                        "zerofill": zerofill,
                    }
            cursor += command_size
        return result


def runtime_floors(binary):
    output = run("otool", "-l", binary, capture=True).stdout.decode()
    floors = []
    for block in output.split("Load command "):
        if "cmd LC_BUILD_VERSION" in block:
            for line in block.splitlines():
                if line.strip().startswith("minos "):
                    floors.append(line.strip().split()[1])
    return floors


def verify_current_resources(app):
    resources = app / "Contents/Resources"
    extension = {p.name: p for p in (ROOT / "Extension").iterdir()
                 if p.is_file() and p.suffix in {".js", ".mjs", ".css", ".html", ".json"}
                 and not p.name.endswith(".test.mjs")}
    paints = {p.name: p for p in (ROOT / "Resources").glob("*Paint.png")}
    paints["KarasunoFlag.png"] = ROOT / "Resources/KarasunoFlag.png"
    for directory, expected in [(resources / "ChromeExtension", extension), (resources, paints)]:
        actual = ({str(p.relative_to(directory)) for p in directory.rglob("*") if p.is_file()}
                  if directory.name == "ChromeExtension" else
                  {p.name for p in directory.iterdir() if p.is_file() and (p.name.endswith("Paint.png") or p.name == "KarasunoFlag.png")})
        if actual != set(expected):
            raise RuntimeError(f"Resource membership differs from current source: {directory.name}: {sorted(actual ^ set(expected))}")
        for name, source in expected.items():
            if not source.is_file() or (directory / name).read_bytes() != source.read_bytes():
                raise RuntimeError(f"Resource differs from current source: {directory.name}/{name}")
    privacy = ROOT / "MacBeats.xcodeproj/Configuration/PrivacyInfo.xcprivacy"
    if (resources / "PrivacyInfo.xcprivacy").read_bytes() != privacy.read_bytes():
        raise RuntimeError("Privacy manifest differs from current source")
    return resources, extension, paints


def verify_bundle_files(app):
    run(sys.executable, ROOT / "scripts/verify-theme-fonts.py", app / "Contents/Resources/ThemeFonts")
    resources, extension, paints = verify_current_resources(app)
    allowed = {"Info.plist", "MacOS/VerciClone", "MacOS/VerciBridge", "_CodeSignature/CodeResources"}
    for path in app.rglob("*"):
        rel = path.relative_to(app)
        if path.is_symlink():
            raise RuntimeError(f"Unexpected app symlink: {rel}")
        if not path.is_file():
            continue
        if rel.parts[0] != "Contents":
            raise RuntimeError(f"Unexpected app file: {rel}")
        content_rel = str(Path(*rel.parts[1:]))
        if content_rel in allowed:
            continue
        if content_rel.startswith("Resources/ThemeFonts/"):
            source = ROOT / content_rel
            if not source.is_file() or source.read_bytes() != path.read_bytes():
                raise RuntimeError(f"Unexpected or modified theme font resource: {rel}")
        elif content_rel.startswith("Resources/ThemeMotion/"):
            source = ROOT / content_rel
            if path.suffix not in {".pdf", ".json"} or not source.is_file() or source.read_bytes() != path.read_bytes():
                raise RuntimeError(f"Unexpected or modified animation artwork: {rel}")
        elif content_rel.startswith("Resources/ChromeExtension/"):
            if path.parent != resources / "ChromeExtension" or path.name not in extension:
                raise RuntimeError(f"Unexpected extension resource: {rel}")
        elif content_rel.startswith("Resources/"):
            if path.parent != resources or path.name not in {"AppIcon.icns", "PrivacyInfo.xcprivacy", *paints}:
                raise RuntimeError(f"Unexpected resource: {rel}")
        else:
            raise RuntimeError(f"Unexpected app content: {rel}")
        if path.suffix in {".swift", ".dSYM", ".pdb", ".map"}:
            raise RuntimeError(f"Source/debug data must not ship: {rel}")
    developer_prefix = str(ROOT.parent.parent.parent).encode() + b"/"
    for path in app.rglob("*"):
        if path.is_file() and (b"/Users/kanhgupt/" in path.read_bytes() or developer_prefix in path.read_bytes()):
            raise RuntimeError(f"Developer path remains in {path.relative_to(app)}")


def guide(version, arch_text):
    return f"""<!doctype html><html lang="en"><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1"><title>Install Mac Beats</title>
<style>body{{margin:0;background:#11131a;color:#eef1f8;font:17px/1.6 -apple-system,BlinkMacSystemFont,sans-serif}}
main{{max-width:760px;margin:6vh auto;padding:36px}}h1{{font-size:48px;letter-spacing:-2px;line-height:1.1;margin:14px 0}}
h2{{font-size:23px;margin-top:32px}}a{{color:#84c5ff}}.tag{{color:#84c5ff;letter-spacing:2px;font-size:12px;text-transform:uppercase}}
.muted{{color:#aab3c6}}li{{margin:12px 0}}code{{font-size:14px;background:#222939;padding:3px 6px;border-radius:5px}}
.box{{padding:20px 24px;background:#1b2130;border-radius:16px;border:1px solid #343f55}}small{{display:block;margin-top:32px;color:#aab3c6}}</style>
<main><div class="tag">Mac Beats · {html.escape(version)}</div><h1>Music, in motion.</h1>
<p class="muted">{html.escape(arch_text)} · macOS 15 or later. Xcode, Command Line Tools, Python and Swift are not needed to run this app.</p>
<div class="box"><h2 style="margin-top:0">Install</h2><ol>
<li>Drag <b>Mac Beats.app</b> onto the <b>Applications</b> shortcut in this disk image.</li>
<li>Open Mac Beats from Applications, then open <b>Setup</b>.</li>
<li>For Spotify or Apple Music’s Mac app, open that app and use <b>Allow</b> in Setup → Music apps. Accept macOS Automation access for each app you use.</li>
<li>For Safari, open a supported music site, then choose <b>Allow</b> under Setup → Safari. Approve macOS Automation. In Safari Settings → Advanced show features for web developers, then enable <b>Allow JavaScript from Apple Events</b> in Develop / Developer Settings. This also applies to other apps you separately authorize to automate Safari. Safari needs no Chrome extension.</li>
<li>For Chrome players, choose <b>Set up Chrome…</b>. In <code>chrome://extensions</code>, enable <b>Developer mode</b> and choose <b>Load unpacked</b>. Copy the folder path displayed in Setup; in Chrome’s folder picker, press <b>⌘⇧G</b>, paste the path, and select that <b>Extension</b> folder.</li>
<li>Open or refresh YouTube Music, Spotify or Apple Music in Chrome and play a song. Approve the bridge’s access to those three music sites. Setup shows the live connection status.</li>
</ol></div>
<h2>Keep the music going</h2><p>Close the window or choose <b>Run in Background</b> (Command-Q) to keep lyrics, lighting and music detection running in the menu bar. Choose <b>Open Mac Beats</b> to return. <b>Quit Completely</b> (Option-Command-Q) stops the app. Idle playback polling slows down when music is paused or disconnected. The app does not restart itself after a full exit, logout or shutdown.</p>
<h2>Choose your setup</h2><p>Settings → Music apps selects your preferred service when several players are playing. A playing source always wins over a paused one. Automatic follows the most recently detected playback start. The optional <b>Audio sync</b> action asks for macOS Audio Recording permission; it analyzes the selected app locally, including other tabs in the selected browser. It does not use the microphone, save audio or upload audio. Lyrics do not require that optional permission.</p>
<p>Desktop lyrics, lock-screen lyrics, lights, colors and displays can be configured independently. The browser Lyrics tab enhancement is available in YouTube Music. Spotify and Apple Music use matched lyric catalogs in the Mac app. Coverage varies; source-supplied word timestamps and estimates remain labeled separately. Browser playback needs a trustworthy public media clock; unsupported or stale clocks are cleared.</p>
<h2>Updates and trust</h2><p>Keep the app in Applications after preparing the bridge. Replacing an older Mac Beats app retains its settings and imports. After an update, prepare the bridge again, reload its existing extension in Chrome, and refresh any open Chrome or Safari music-player tabs.</p>
<p><b>This local build is ad hoc signed and has not been notarized by Apple.</b> It does not carry normal Developer ID distribution approval. Only open it if you trust its sender; see <a href="https://support.apple.com/102445">Apple’s instructions for opening a trusted unnotarized app</a>. Public distribution normally uses <a href="https://developer.apple.com/developer-id/">Developer ID and Apple notarization</a>. Lock-screen integration uses private macOS APIs and may change with future macOS updates.</p>
<p>After copying the app, eject this disk image. The app does not need the disk image to stay mounted.</p>
<small>Made by<br><a href="https://github.com/kanha-dev">github:kanha-dev</a><br>Original Mac Beats artwork and implementation. No original Verci app, license, user data, caches or development source is included.</small></main></html>"""


def main():
    global REPORT_DIR
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--universal", action="store_true", help="Try a separate Intel release build and package Universal 2; retain arm64 if compilation is unavailable")
    parser.add_argument("--app", type=Path, default=ROOT / "build/Mac Beats.app")
    args = parser.parse_args()
    source = args.app.resolve()
    info = plistlib.loads((source / "Contents/Info.plist").read_bytes())
    if info["CFBundleIdentifier"] != "local.verciclone.app":
        raise RuntimeError("Unexpected app identity")
    version = info["CFBundleShortVersionString"]
    build = info["CFBundleVersion"]
    report_version = version if version.split(".")[-1] != "0" else ".".join(version.split(".")[:2])
    REPORT_DIR = ROOT / ("build/distribution-" + report_version)
    REPORT_DIR.mkdir(parents=True, exist_ok=True)
    dist = ROOT / "dist"
    dist.mkdir(exist_ok=True)
    installed = Path.home() / "Applications/Mac Beats.app"
    installed_matches = manifest(installed) == manifest(source) if installed.is_dir() else None
    if installed_matches is False:
        raise RuntimeError("Build bundle differs from installed app; resolve provenance before packaging")
    run("codesign", "--verify", "--deep", "--strict", source)
    stage = REPORT_DIR / "staging"
    if stage.exists():
        shutil.rmtree(stage)
    stage.mkdir()
    app = stage / "Mac Beats.app"
    run("ditto", "--norsrc", "--noextattr", source, app)
    shutil.rmtree(app / "Contents/Resources/Verci.iconset", ignore_errors=True)
    names = ["VerciClone", "VerciBridge"]
    architecture = "arm64"
    intel = {"requested": args.universal, "compiled": False, "hardware_tested": False}
    original_arm_sections = {}
    original_intel_sections = {}
    for name in names:
        binary = app / "Contents/MacOS" / name
        if architectures(binary) != ["arm64"]:
            raise RuntimeError("Expected the current Apple Silicon release input")
        original_arm_sections[name] = thin_sections(binary, "arm64")
        run("xcrun", "strip", "-S", "-x", binary)
        if thin_sections(binary, "arm64") != original_arm_sections[name]:
            raise RuntimeError("Stripping changed an arm64 executable/data section")
    if args.universal:
        cross = REPORT_DIR / "intel-build"
        command = ["swift", "build", "-c", "release", "--triple", "x86_64-apple-macosx15.0", "--scratch-path", str(cross), "-Xswiftc", "-gnone"]
        log = REPORT_DIR / "intel-build.log"
        with log.open("wb") as handle:
            result = subprocess.run(command, cwd=ROOT, stdout=handle, stderr=subprocess.STDOUT)
        intel["build_exit_code"] = result.returncode
        intel["log"] = str(log.relative_to(ROOT))
        if result.returncode == 0:
            bin_result = run(*command, "--show-bin-path", capture=True)
            intel_bin = Path(bin_result.stdout.decode().strip())
            for name in names:
                other = intel_bin / name
                if architectures(other) != ["x86_64"]:
                    raise RuntimeError("Unexpected Intel slice")
                original_intel_sections[name] = thin_sections(other, "x86_64")
                run("xcrun", "strip", "-S", "-x", other)
                if thin_sections(other, "x86_64") != original_intel_sections[name]:
                    raise RuntimeError("Stripping changed an Intel executable/data section")
                binary = app / "Contents/MacOS" / name
                fat = binary.with_name(name + ".universal")
                run("lipo", "-create", binary, other, "-output", fat)
                fat.replace(binary)
                if thin_sections(binary, "arm64") != original_arm_sections[name]:
                    raise RuntimeError("Universal assembly changed an arm64 executable/data section")
                if thin_sections(binary, "x86_64") != original_intel_sections[name]:
                    raise RuntimeError("Universal assembly changed an Intel executable/data section")
            intel["compiled"] = True
            architecture = "universal2"
        else:
            print("Intel compilation unavailable; packaging verified arm64 release. See", log)
    run("codesign", "--force", "--sign", "-", "--timestamp=none", app / "Contents/MacOS/VerciBridge")
    run("codesign", "--force", "--sign", "-", "--timestamp=none", app)
    run("codesign", "--verify", "--deep", "--strict", app)
    for name in names:
        if thin_sections(app / "Contents/MacOS" / name, "arm64") != original_arm_sections[name]:
            raise RuntimeError("Signing changed an arm64 executable/data section")
        if intel["compiled"] and thin_sections(app / "Contents/MacOS" / name, "x86_64") != original_intel_sections[name]:
            raise RuntimeError("Signing changed an Intel executable/data section")
    verify_bundle_files(app)
    bridge_test = run(sys.executable, ROOT / "scripts/test-bridge.py", "--binary", app / "Contents/MacOS/VerciBridge", capture=True, check=False)
    (REPORT_DIR / "native-host-tests.log").write_bytes(bridge_test.stdout + bridge_test.stderr)
    bridge_test.check_returncode()
    extension = json.loads((app / "Contents/Resources/ChromeExtension/manifest.json").read_text())
    os.symlink("/Applications", stage / "Applications")
    arch_text = "Apple Silicon and Intel (Universal 2; Intel not hardware-tested)" if intel["compiled"] else "Apple Silicon (M1 or later)"
    (stage / "Read Me — Install Mac Beats.html").write_text(guide(version, arch_text))
    dmg = dist / f"Mac-Beats-{version}-{architecture}.dmg"
    run("hdiutil", "create", "-ov", "-format", "UDZO", "-imagekey", "zlib-level=9", "-fs", "HFS+", "-volname", f"Mac Beats {version}", "-srcfolder", stage, dmg)
    run("hdiutil", "verify", dmg)
    image_info = plistlib.loads(run("hdiutil", "imageinfo", "-plist", dmg, capture=True).stdout)
    encrypted = image_info.get("Properties", {}).get("Encrypted")
    if encrypted is not False:
        raise RuntimeError("Disk image is encrypted or encryption state is unavailable")
    with tempfile.TemporaryDirectory(prefix="macbeats-dmg-verify-") as tmp:
        mount = Path(tmp) / "volume"
        attach = run("hdiutil", "attach", "-readonly", "-nobrowse", "-noautoopen", "-mountpoint", mount, "-plist", dmg, capture=True)
        attached = plistlib.loads(attach.stdout)
        try:
            entities = attached["system-entities"]
            mounted = next(e for e in entities if e.get("mount-point") and Path(e["mount-point"]).resolve() == mount.resolve())
            disk = run("diskutil", "info", "-plist", mounted["dev-entry"], capture=True)
            disk_info = plistlib.loads(disk.stdout)
            if disk_info.get("Writable") is not False:
                raise RuntimeError("Verification volume is not read-only")
            if manifest(mount) != manifest(stage):
                # HFS+ may introduce its own hidden housekeeping directories; app and payload are checked below.
                allowed_top = {"Mac Beats.app", "Applications", "Read Me — Install Mac Beats.html", ".fseventsd", ".Trashes", ".HFS+ Private Directory Data\r"}
                if set(p.name for p in mount.iterdir()) - allowed_top:
                    raise RuntimeError("Unexpected disk-image payload")
            if not (mount / "Applications").is_symlink() or os.readlink(mount / "Applications") != "/Applications":
                raise RuntimeError("Applications shortcut is invalid")
            if manifest(mount / "Mac Beats.app") != manifest(app):
                raise RuntimeError("Mounted application bytes changed")
            if sha(mount / "Read Me — Install Mac Beats.html") != sha(stage / "Read Me — Install Mac Beats.html"):
                raise RuntimeError("Mounted setup guide changed")
            copied = Path(tmp) / "Copied Mac Beats.app"
            run("ditto", "--norsrc", "--noextattr", mount / "Mac Beats.app", copied)
            if manifest(copied) != manifest(app):
                raise RuntimeError("Copied app does not match the staged app")
            run("codesign", "--verify", "--deep", "--strict", copied)
            verify_bundle_files(copied)
        finally:
            run("hdiutil", "detach", mount)
    digest = sha(dmg)
    checksum = dmg.with_suffix(".dmg.sha256")
    checksum.write_text(f"{digest}  {dmg.name}\n")
    file_manifest = manifest(app)
    (REPORT_DIR / "app-manifest.json").write_text(json.dumps(file_manifest, indent=2) + "\n")
    report = {
        "created_at_utc": datetime.now(timezone.utc).isoformat(),
        "version": version, "build": build, "bundle_id": info["CFBundleIdentifier"],
        "input_matches_installed_app": installed_matches,
        "input_app": size(source), "distributed_app": size(app),
        "dmg": {"path": str(dmg.relative_to(ROOT)), "bytes": dmg.stat().st_size, "sha256": digest,
                "read_only": True, "encrypted": encrypted, "format": "UDZO", "verified": True},
        "architecture": architecture, "intel": intel,
        "minimum_macos": info["LSMinimumSystemVersion"],
        "binaries": {name: {"bytes": (app / "Contents/MacOS" / name).stat().st_size,
                    "architectures": architectures(app / "Contents/MacOS" / name),
                    "minimum_macos_from_macho": runtime_floors(app / "Contents/MacOS" / name),
                    "arm64_sections_preserved": True,
                    "intel_sections_preserved": True if intel["compiled"] else None,
                    "sha256": sha(app / "Contents/MacOS" / name)} for name in names},
        "chrome_bridge_version": extension["version"],
        "signature": {"type": "ad hoc", "notarized": False, "developer_id": False, "strict_verification_passed": True},
        "checks": {"read_only_mount": True, "copy_out_hashes_and_signature": True,
                   "applications_shortcut": True, "payload_allowlist": True, "developer_paths_absent": True,
                   "debug_and_local_symbols_stripped": True, "no_swift_development_source_or_test_files": True,
                   "no_userdata_or_caches": True, "arm64_executable_data_sections_preserved": True,
                   "intel_executable_data_sections_preserved": True if intel["compiled"] else None,
                   "native_host_tests_passed": True},
        "limits": ["No Intel Mac hardware runtime test", "Ad hoc signature is not Apple notarization", "Chrome extension JavaScript and runtime Metal source remain inspectable executable resources"],
    }
    (REPORT_DIR / "verification.json").write_text(json.dumps(report, indent=2) + "\n")
    print(json.dumps(report, indent=2))


if __name__ == "__main__":
    main()
