#!/usr/bin/env python3
"""Inspect the native Mac Xcode graph; this does not compile with Xcode."""
from pathlib import Path
import json
import plistlib
import subprocess
from xml.etree import ElementTree as ET

ROOT = Path(__file__).resolve().parents[2]
PROJECT = ROOT / "MacBeats.xcodeproj"
checks = 0


def expect(condition, message):
    global checks
    checks += 1
    if not condition:
        raise AssertionError(message)


document = json.loads(subprocess.run(["plutil", "-convert", "json", "-o", "-", str(PROJECT / "project.pbxproj")],
                                     check=True, capture_output=True, text=True).stdout)
objects = document["objects"]
project = objects[document["rootObject"]]
expect(project["isa"] == "PBXProject", "Root is a real PBXProject")
expect(project["projectDirPath"] == "" and project["projectRoot"] == "", "No external project root")
targets = {objects[key]["name"]: (key, objects[key]) for key in project["targets"]}
expect(set(targets) == {"Mac Beats", "VerciBridge"}, "Exactly a native app and native messaging host")
app_id, app = targets["Mac Beats"]
host_id, host = targets["VerciBridge"]
expect(app["productType"] == "com.apple.product-type.application", "Real native application target")
expect(host["productType"] == "com.apple.product-type.tool", "Real native tool target")
expect(not project.get("packageReferences"), "No remote or external Swift package dependency")
expect(not any(value["isa"] == "PBXShellScriptBuildPhase" for value in objects.values()), "Native build has no shell-script dependency")

singular_edges = {"fileRef", "productRef", "buildConfigurationList", "productReference", "target", "targetProxy", "containerPortal", "remoteGlobalIDString", "mainGroup", "productRefGroup"}
plural_edges = {"targets", "buildPhases", "dependencies", "buildConfigurations", "children", "files"}
for key, value in objects.items():
    for field in singular_edges.intersection(value):
        expect(value[field] in objects, f"Object edge {key}.{field} resolves")
    for field in plural_edges.intersection(value):
        expect(all(item in objects for item in value[field]), f"Object edge {key}.{field} resolves")
    if value["isa"] == "PBXFileReference" and value.get("sourceTree") == "SOURCE_ROOT":
        relative = Path(value["path"])
        expect(not relative.is_absolute() and ".." not in relative.parts, f"File reference is contained: {relative}")
        folder_reference = value.get("lastKnownFileType") == "folder"
        expect((ROOT / relative).is_dir() if folder_reference else (ROOT / relative).is_file(), f"File reference exists: {relative}")
        if folder_reference:
            expect(str(relative) in {"Resources/ThemeFonts", "Resources/ThemeMotion"}, "Only local fonts and animation artwork are folder references")


def phases(target, isa):
    return [objects[key] for key in target["buildPhases"] if objects[key]["isa"] == isa]


def phase_paths(phase):
    return [objects[objects[key]["fileRef"]]["path"] for key in phase["files"]]


for name, target, folder in [("app", app, "Sources/VerciClone"), ("host", host, "Sources/VerciBridge")]:
    sources = phases(target, "PBXSourcesBuildPhase")
    expected = sorted(str(path.relative_to(ROOT)) for path in (ROOT / folder).glob("*.swift"))
    actual = sorted(phase_paths(sources[0]))
    expect(len(sources) == 1 and actual == expected and len(actual) == len(set(actual)), f"{name} Swift source membership matches actual source folder")
expect(len(app["dependencies"]) == 1 and objects[app["dependencies"][0]]["target"] == host_id, "App builds the Chrome host dependency")
copies = phases(app, "PBXCopyFilesBuildPhase")
expect(len(copies) == 2, "Exactly two native copy phases")
host_copy = next(phase for phase in copies if str(phase["dstSubfolderSpec"]) == "6")
chrome_copy = next(phase for phase in copies if str(phase["dstSubfolderSpec"]) == "7")
expect(host_copy["dstPath"] == "" and phase_paths(host_copy) == ["VerciBridge"], "Host copied to app Contents/MacOS")
expect("CodeSignOnCopy" in objects[host_copy["files"][0]]["settings"]["ATTRIBUTES"], "Embedded host signed consistently")
chrome_files = {"manifest.json", "content.js", "page-controls.js", "probe.js", "worker.mjs", "protocol.mjs", "native-lyrics.js", "web-probe.js", "lyrics-panel.js", "lyrics-protocol.js", "popup.html", "popup.js", "popup.css"}
expect(chrome_copy["dstPath"] == "ChromeExtension" and set(phase_paths(chrome_copy)) == {"Extension/" + name for name in chrome_files}, "Only complete Chrome runtime is copied under Resources/ChromeExtension")
resources = phase_paths(phases(app, "PBXResourcesBuildPhase")[0])
expected_resources = {str(path.relative_to(ROOT)) for path in (ROOT / "Resources").glob("*Paint.png")} | {"Resources/KarasunoFlag.png", "Resources/ThemeFonts", "Resources/ThemeMotion", "MacBeats.xcodeproj/Configuration/AppIcon.icns", "MacBeats.xcodeproj/Configuration/PrivacyInfo.xcprivacy"}
expect(set(resources) == expected_resources and len(resources) == len(expected_resources), "Paint, animation art, original icon and privacy resources exactly match")
subprocess.run(["python3", str(ROOT / "scripts/verify-theme-fonts.py"), str(ROOT / "Resources/ThemeFonts")], check=True)
motion_files = [p for p in (ROOT / "Resources/ThemeMotion").rglob("*") if p.is_file()]
expect(bool(motion_files), "Animation artwork is present in the source transfer")
for path in motion_files:
    expect(not path.is_symlink() and path.suffix in {".pdf", ".json"}, "Animation folder contains only runtime artwork/metadata")
    if path.suffix == ".pdf":
        expect(path.read_bytes().startswith(b"%PDF-"), "Animation artwork has a real PDF signature")


project_settings = [objects[key]["buildSettings"] for key in objects[project["buildConfigurationList"]]["buildConfigurations"]]
for settings in project_settings:
    expect(settings["MACOSX_DEPLOYMENT_TARGET"] == "15.0" and settings["SDKROOT"] == "macosx", "Native macOS 15 SDK deployment")
    expect(settings["SWIFT_VERSION"] == "5.0", "Swift language mode matches production SPM")
    expect(settings["ARCHS"] == "$(ARCHS_STANDARD)", "Apple Silicon/Intel standard architectures")
for target in [app, host]:
    for key in objects[target["buildConfigurationList"]]["buildConfigurations"]:
        settings = objects[key]["buildSettings"]
        expect(settings["CODE_SIGN_STYLE"] == "Manual" and settings["CODE_SIGN_IDENTITY"] == "-", "Local ad-hoc signing needs no developer identity")
        expect(settings["ENABLE_APP_SANDBOX"] == "NO" and settings["ENABLE_HARDENED_RUNTIME"] == "NO", "Matches current unsandboxed local runtime")
        expect(not settings.get("DEVELOPMENT_TEAM") and not settings.get("CODE_SIGN_ENTITLEMENTS"), "No bundled team or invented entitlement")
app_settings = [objects[key]["buildSettings"] for key in objects[app["buildConfigurationList"]]["buildConfigurations"]]
for settings in app_settings:
    expect(settings["PRODUCT_BUNDLE_IDENTIFIER"] == "local.verciclone.app" and settings["EXECUTABLE_NAME"] == "VerciClone", "Existing settings/consent identity preserved")
    expect(settings["INFOPLIST_FILE"] == "MacBeats.xcodeproj/Configuration/Info.plist", "Local source Info.plist")
info = plistlib.loads((PROJECT / "Configuration/Info.plist").read_bytes())
expect(info["LSMinimumSystemVersion"] == "15.0" and info["LSUIElement"] is True, "Agent bundle has macOS 15 floor")
expect(info["NSHighResolutionCapable"] is True and info["CFBundleIconFile"] == "AppIcon", "Retina and original icon configured")
expect(info["NSAudioCaptureUsageDescription"] and info["NSAppleEventsUsageDescription"], "Audio and Automation usage descriptions provided")
expect(set(info["CFBundleURLTypes"][0]["CFBundleURLSchemes"]) == {"macbeats", "verci-local"}, "Existing app link schemes preserved")
cli_text = (ROOT / "scripts/build-app.sh").read_text()
cli_info = plistlib.loads(cli_text.split("<<'PLIST'\n", 1)[1].split("\nPLIST", 1)[0].encode())
for settings in app_settings:
    expect(settings["MARKETING_VERSION"] == cli_info["CFBundleShortVersionString"] and settings["CURRENT_PROJECT_VERSION"] == cli_info["CFBundleVersion"], "Xcode and CLI build version match")
expect(info["LSUIElement"] == cli_info["LSUIElement"], "CLI and Xcode agent declaration match")
privacy = plistlib.loads((PROJECT / "Configuration/PrivacyInfo.xcprivacy").read_bytes())
expect(privacy["NSPrivacyTracking"] is False, "Required-reason API manifest does not enable tracking")
privacy_reasons = {row["NSPrivacyAccessedAPIType"]: row["NSPrivacyAccessedAPITypeReasons"] for row in privacy["NSPrivacyAccessedAPITypes"]}
expect(privacy_reasons == {"NSPrivacyAccessedAPICategorySystemBootTime": ["35F9.1"],
                           "NSPrivacyAccessedAPICategoryUserDefaults": ["CA92.1"],
                           "NSPrivacyAccessedAPICategoryFileTimestamp": ["C617.1", "3B52.1"]},
       "Required reasons cover local timing/preferences, app-owned cache metadata and user-selected wallpaper metadata")
scheme = ET.parse(PROJECT / "xcshareddata/xcschemes/Mac Beats.xcscheme")
references = scheme.findall(".//BuildableReference")
expect(len(references) == 3 and all(ref.attrib["BlueprintIdentifier"] == app_id for ref in references), "Shared scheme builds/runs/profiles real app target")
expect(all(ref.attrib["ReferencedContainer"] == "container:MacBeats.xcodeproj" for ref in references), "Scheme is relocatable")
print(f"Mac Xcode project: {checks} graph/configuration checks passed; native Xcode compilation remains unverified")
