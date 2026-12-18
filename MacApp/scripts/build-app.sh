#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
python3 scripts/verify-theme-fonts.py Resources/ThemeFonts
swift build -c release
binary_dir="$(swift build -c release --show-bin-path)"
mkdir -p "$PWD/build"
assembly_dir="$(mktemp -d "$PWD/build/.Mac-Beats-assembly.XXXXXX")"
trap 'rm -rf "$assembly_dir"' EXIT
bundle_dir="$assembly_dir/Mac Beats.app"
mkdir -p "$bundle_dir/Contents/MacOS" "$bundle_dir/Contents/Resources"
cp Resources/*Paint.png Resources/KarasunoFlag.png "$bundle_dir/Contents/Resources/"
cp -R Resources/ThemeFonts "$bundle_dir/Contents/Resources/"
python3 - "$PWD/Resources/ThemeMotion" "$bundle_dir/Contents/Resources/ThemeMotion" <<'PYMOTION'
import pathlib, shutil, sys
source, destination = map(pathlib.Path, sys.argv[1:])
if not source.is_dir() or not (source / 'HinataSpikeVector-v1.pdf').is_file():
    raise SystemExit('Required reference animation artwork is missing')
for path in source.rglob('*'):
    if path.is_symlink() or (path.is_file() and path.suffix not in {'.pdf', '.json'}):
        raise SystemExit('Unexpected animation resource: ' + str(path))
if destination.exists():
    shutil.rmtree(destination)
shutil.copytree(source, destination)
PYMOTION
python3 scripts/verify-theme-fonts.py "$bundle_dir/Contents/Resources/ThemeFonts"
cp MacBeats.xcodeproj/Configuration/PrivacyInfo.xcprivacy "$bundle_dir/Contents/Resources/"
cp "$binary_dir/VerciClone" "$bundle_dir/Contents/MacOS/VerciClone"
cp "$binary_dir/VerciBridge" "$bundle_dir/Contents/MacOS/VerciBridge"
python3 - "$PWD/Extension" "$bundle_dir/Contents/Resources/ChromeExtension" <<'PY'
import pathlib, shutil, sys
source, destination = map(pathlib.Path, sys.argv[1:])
destination.mkdir(parents=True, exist_ok=True)
for path in source.iterdir():
    if path.is_file() and path.suffix in {'.js', '.mjs', '.css', '.html', '.json'} and not path.name.endswith('.test.mjs'):
        shutil.copy2(path, destination / path.name)
PY
swift scripts/make-icon.swift "$bundle_dir/Contents/Resources"
iconutil -c icns "$bundle_dir/Contents/Resources/Verci.iconset" -o "$bundle_dir/Contents/Resources/AppIcon.icns"
# Only the completed icon is used at runtime, matching the native Xcode target.
rm -rf "$bundle_dir/Contents/Resources/Verci.iconset"
cat > "$bundle_dir/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.verciclone.app</string>
<key>CFBundleName</key><string>Mac Beats</string>
<key>CFBundleDisplayName</key><string>Mac Beats</string>
<key>CFBundleExecutable</key><string>VerciClone</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundleShortVersionString</key><string>1.56.0</string>
<key>CFBundleVersion</key><string>73</string>
<key>LSMinimumSystemVersion</key><string>15.0</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
<key>NSPrincipalClass</key><string>NSApplication</string>
<key>NSAudioCaptureUsageDescription</key><string>Mac Beats analyzes audio from the selected Safari, Chrome, Spotify or Music app locally to synchronize screen lighting. No microphone is used; audio is never saved or uploaded.</string>
<key>NSAppleEventsUsageDescription</key><string>Mac Beats reads song details and playback time from Safari, Spotify and Music, and sends playback controls to the selected player. Each app is connected only after you allow Automation access.</string>
<key>CFBundleURLTypes</key><array><dict><key>CFBundleURLName</key><string>local.macbeats</string><key>CFBundleURLSchemes</key><array><string>macbeats</string><string>verci-local</string></array></dict></array>
</dict></plist>
PLIST
codesign --force --sign - --timestamp=none "$bundle_dir/Contents/MacOS/VerciBridge"
codesign --force --sign - --timestamp=none "$bundle_dir"
codesign --verify --deep --strict "$bundle_dir"
# Publish only after complete assembly and signature verification. A removed
# source/resource can never survive from a previous generated app bundle.
rm -rf "$PWD/build/Mac Beats.app"
mv "$bundle_dir" "$PWD/build/Mac Beats.app"
print "Built $PWD/build/Mac Beats.app"
