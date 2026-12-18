#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
bundle_dir="$PWD/build/Mac Beats.app"
destination="$HOME/Applications/Mac Beats.app"
support_dir="$HOME/Library/Application Support/VerciClone"
host_dir="$HOME/Library/Application Support/Google/Chrome/NativeMessagingHosts"
if [[ ! -x "$bundle_dir/Contents/MacOS/VerciClone" ]]; then
    print -u2 "Build the app first with ./scripts/build-app.sh"
    exit 1
fi
if [[ -e "$destination/Contents/Info.plist" ]]; then
    existing_id=$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$destination/Contents/Info.plist")
    if [[ "$existing_id" != "local.verciclone.app" ]]; then
        print -u2 "A different app already exists at $destination; refusing to replace it."
        exit 1
    fi
fi
if [[ "${1:-}" != "--app-only" ]]; then
    # Validate ownership before stopping the app or copying any installed files.
    python3 scripts/register-chrome-host.py check "$destination" "$host_dir"
fi
# The native app and developer installer share one extension path/ownership
# implementation. This preflight runs before stopping or replacing the app.
chrome_setup_directory="$(mktemp -d "${TMPDIR:-/tmp}/mac-beats-chrome-setup.XXXXXX")"
trap 'rm -rf "$chrome_setup_directory"' EXIT
swiftc -swift-version 5 Sources/VerciClone/MacBeatsChromeSetup.swift scripts/prepare-chrome-extension.swift -o "$chrome_setup_directory/prepare"
"$chrome_setup_directory/prepare" check "$bundle_dir" "$HOME"
mkdir -p "$HOME/Applications" "$support_dir"
swift scripts/stop-app.swift
ditto "$bundle_dir" "$destination"
# Older CLI builds kept the icon compiler's input folder inside the app.
# ditto merges bundles, so retire that known generated input on updates too.
rm -rf "$destination/Contents/Resources/Verci.iconset"
"$chrome_setup_directory/prepare" write "$bundle_dir" "$HOME"
if [[ "${1:-}" != "--app-only" ]]; then
    python3 scripts/register-chrome-host.py write "$destination" "$host_dir"
fi
codesign --verify --deep --strict "$destination"
print "Installed $destination"
print "Chrome extension: $HOME/Library/Application Support/Mac Beats/Extension"
python3 - <<'PY'
import pathlib, plistlib, shutil, time
home = pathlib.Path.home()
for name, expected in [('Verci', 'local.verciclone.app'), ('Lumn', 'local.lumnclone.launcher')]:
    old = home / 'Applications' / (name + '.app')
    info = old / 'Contents/Info.plist'
    if info.exists() and plistlib.loads(info.read_bytes()).get('CFBundleIdentifier') == expected:
        archive = home / 'Library/Application Support/VerciClone/Previous Apps'
        archive.mkdir(parents=True, exist_ok=True)
        destination = archive / (name + '-' + str(int(time.time())) + '.app')
        shutil.move(str(old), str(destination))
        print('Archived previous local launcher:', destination.name)
PY
