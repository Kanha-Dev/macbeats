#!/usr/bin/env python3
"""Temporary homes only; installer stop/copy/sign commands are inert stubs."""
import importlib.util
import json
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
specification = importlib.util.spec_from_file_location("registration", ROOT / "scripts/register-chrome-host.py")
registration = importlib.util.module_from_spec(specification)
specification.loader.exec_module(registration)


def main():
    checks = 0

    def expect(condition, message):
        nonlocal checks
        assert condition, message
        checks += 1

    with tempfile.TemporaryDirectory(prefix="Mac Beats CLI setup ") as directory:
        temporary = Path(directory)
        app = temporary / "Home with spaces/Applications/Mac Beats.app"
        folder = temporary / "Home with spaces/Chrome Native Hosts"
        host = folder / f"{registration.HOST_NAME}.json"
        registration.check_registration(folder)
        expect(not folder.exists(), "Fresh preflight creates no directories")
        registration.register(app, folder)
        value = json.loads(host.read_text())
        expect(value["name"] == registration.HOST_NAME, "Stable host name")
        expect(value["allowed_origins"] == registration.ALLOWED_ORIGINS, "Exact existing extension origin")
        expect(value["path"] == str(app / "Contents/MacOS/VerciBridge"), "Paths with spaces remain exact JSON values")
        expect(value["type"] == "stdio", "Native host stays stdio")
        unrelated = folder / "other.host.json"
        unrelated.write_text("Do not alter")
        moved = temporary / "Different App Location/Mac Beats.app"
        registration.register(moved, folder)
        expect(json.loads(host.read_text())["path"] == str(moved / "Contents/MacOS/VerciBridge"), "Own registration can update its app path")
        expect(unrelated.read_text() == "Do not alter", "Unrelated host files preserved")
        expect(not list(folder.glob("*.tmp")), "Atomic publication leaves no temporary files")
        invalid = [
            b"{broken JSON",
            b"[]",
            json.dumps({"name": "another.host", "allowed_origins": registration.ALLOWED_ORIGINS}).encode(),
            json.dumps({"name": registration.HOST_NAME, "allowed_origins": ["chrome-extension://foreign/"]}).encode(),
            json.dumps({"name": registration.HOST_NAME, "allowed_origins": registration.ALLOWED_ORIGINS + ["chrome-extension://extra/"]}).encode(),
        ]
        for content in invalid:
            host.write_bytes(content)
            for action in [lambda: registration.check_registration(folder), lambda: registration.register(app, folder)]:
                try:
                    action()
                    raise AssertionError("Unknown or malformed registration was accepted")
                except registration.RegistrationError:
                    expect(host.read_bytes() == content, "Rejected registration remains byte-for-byte intact")
        host.unlink()
        host.symlink_to(folder / "missing-target.json")
        try:
            registration.register(app, folder)
            raise AssertionError("Dangling registration symlink was accepted")
        except registration.RegistrationError:
            expect(host.is_symlink(), "Dangling registration symlink retained")

        # Execute the real installer script in a temporary repository/home.
        # Swift, ditto and codesign only append to a temporary call log: no app
        # process is stopped, no real app is installed, and no user file is read.
        repository = temporary / "Fixture Repository"
        (repository / "scripts").mkdir(parents=True)
        (repository / "Extension").mkdir()
        binary = repository / "build/Mac Beats.app/Contents/MacOS/VerciClone"
        binary.parent.mkdir(parents=True); binary.write_text("fixture"); binary.chmod(0o755)
        bridge_binary = binary.with_name("VerciBridge")
        bridge_binary.write_text("fixture bridge"); bridge_binary.chmod(0o755)
        assets = binary.parents[1] / "Resources/ChromeExtension"
        shutil.copytree(ROOT / "Extension", assets,
                        ignore=shutil.ignore_patterns("*.test.mjs", "README.md"))
        (repository / "Sources/VerciClone").mkdir(parents=True)
        shutil.copy2(ROOT / "Sources/VerciClone/MacBeatsChromeSetup.swift", repository / "Sources/VerciClone/MacBeatsChromeSetup.swift")
        for name in ["install-app.sh", "register-chrome-host.py", "prepare-chrome-extension.swift"]:
            shutil.copy2(ROOT / "scripts" / name, repository / "scripts" / name)
        stubs = temporary / "inert commands"; stubs.mkdir()
        log = temporary / "calls.txt"
        for command in ["swift", "ditto", "codesign"]:
            path = stubs / command
            path.write_text('#!/bin/sh\nprintf "%s\\n" "' + command + '" >> "$MAC_BEATS_TEST_CALL_LOG"\n')
            path.chmod(0o755)
        fake_home = temporary / "Installer Home"
        actual_folder = fake_home / "Library/Application Support/Google/Chrome/NativeMessagingHosts"
        actual_folder.mkdir(parents=True)
        actual_host = actual_folder / f"{registration.HOST_NAME}.json"
        environment = dict(os.environ, HOME=str(fake_home), MAC_BEATS_TEST_CALL_LOG=str(log),
                           PATH=str(stubs) + os.pathsep + str(Path(sys.executable).parent) + os.pathsep + os.environ["PATH"])
        foreign = b'{"name":"foreign.host","allowed_origins":["chrome-extension://other/"]}'
        actual_host.write_bytes(foreign)
        run = subprocess.run(["/bin/zsh", str(repository / "scripts/install-app.sh")], env=environment, capture_output=True, text=True)
        expect(run.returncode != 0, "Actual installer refuses foreign registration")
        expect(not log.exists(), "Foreign preflight runs before stop, copy and signing")
        expect(actual_host.read_bytes() == foreign, "Actual installer preserves foreign file")
        canonical = fake_home / "Library/Application Support/Mac Beats/Extension"
        canonical.mkdir(parents=True)
        (canonical / "foreign.txt").write_text("Keep untouched")
        run = subprocess.run(["/bin/zsh", str(repository / "scripts/install-app.sh"), "--app-only"], env=environment, capture_output=True, text=True)
        expect(run.returncode != 0, "Canonical ownership preflight also applies to app-only install")
        expect(not log.exists(), "Foreign extension preflight happens before stop/copy/sign")
        expect((canonical / "foreign.txt").read_text() == "Keep untouched" and len(list(canonical.iterdir())) == 1,
               "Foreign canonical folder is preserved exactly")
        shutil.rmtree(canonical)
        legacy = fake_home / "Library/Application Support/VerciClone/Extension"
        shutil.copytree(assets, legacy)
        (legacy / "probe.js").write_text("previous buggy version")
        (legacy / "notes.txt").write_text("Keep legacy notes")
        run = subprocess.run(["/bin/zsh", str(repository / "scripts/install-app.sh"), "--app-only"], env=environment, capture_output=True, text=True)
        expect(run.returncode == 0, "App-only bypasses host ownership validation: " + run.stderr)
        expect(actual_host.read_bytes() == foreign, "App-only never writes host registration")
        expect(log.read_text().splitlines() == ["swift", "ditto", "codesign"], "Only inert fixture commands were invoked")
        for name in ["manifest.json", "content.js", "page-controls.js", "probe.js", "worker.mjs", "protocol.mjs", "native-lyrics.js", "web-probe.js", "lyrics-panel.js", "lyrics-protocol.js", "popup.html", "popup.js", "popup.css"]:
            expect((canonical / name).read_bytes() == (assets / name).read_bytes(), "Canonical production asset copied exactly: " + name)
            expect((legacy / name).read_bytes() == (assets / name).read_bytes(), "Existing Chrome load path gets rolled-back asset: " + name)
        expect((legacy / "notes.txt").read_text() == "Keep legacy notes", "Legacy user notes are preserved")
        expect(str(canonical) in run.stdout, "Installer prints readable product-named absolute path")
        log.unlink()
        actual_host.write_text(json.dumps({"name": registration.HOST_NAME, "allowed_origins": registration.ALLOWED_ORIGINS, "path": "/old/app"}))
        run = subprocess.run(["/bin/zsh", str(repository / "scripts/install-app.sh")], env=environment, capture_output=True, text=True)
        expect(run.returncode == 0, "Normal installer accepts existing own registration")
        expect(json.loads(actual_host.read_text())["path"] == str(fake_home / "Applications/Mac Beats.app/Contents/MacOS/VerciBridge"), "Normal installer publishes installed app path")

    output = ROOT / "build/setup-1.14/cli-registration.json"
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(json.dumps({"passed": True, "checks": checks, "scope": "Temporary homes and repository; actual installer entry with inert stop/copy/sign stubs. No real app stopped/installed and no user registration or Chrome setting changed."}, indent=2) + "\n")
    print(f"PASS {checks} CLI registration checks; no real app or user host touched")


if __name__ == "__main__":
    main()
