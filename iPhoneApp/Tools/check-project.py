#!/usr/bin/env python3
"""Validate the iOS project graph/configuration without pretending to compile it."""
from __future__ import annotations

import contextlib
import argparse
import hashlib
import importlib.util
import io
import json
from pathlib import Path
import plistlib
import subprocess
import struct
import sys
import tempfile
from xml.etree import ElementTree as ET

# Inspecting the generator must not add files to a verified transfer bundle.
sys.dont_write_bytecode = True

MOBILE = Path(__file__).resolve().parent.parent
ROOT = MOBILE.parent
PROJECT = MOBILE / "MacBeatsMobile.xcodeproj"
checks = 0
configured = False


def expect(condition: bool, message: str) -> None:
    global checks
    checks += 1
    if not condition:
        raise AssertionError(message)


def read_project() -> dict:
    result = subprocess.run(
        ["plutil", "-convert", "json", "-o", "-", str(PROJECT / "project.pbxproj")],
        check=True, capture_output=True, text=True,
    )
    return json.loads(result.stdout)


def main() -> None:
    for path in [PROJECT / "project.pbxproj", MOBILE / "Configuration/App-Info.plist", MOBILE / "Configuration/Widget-Info.plist"]:
        result = subprocess.run(["plutil", "-lint", str(path)], capture_output=True, text=True)
        expect(result.returncode == 0, f"plutil failed for {path.name}: {result.stdout}{result.stderr}")
    document = read_project()
    objects = document["objects"]
    project = objects[document["rootObject"]]
    expect(project["isa"] == "PBXProject", "Root is a PBXProject")
    targets = {objects[key]["name"]: (key, objects[key]) for key in project["targets"]}
    expect(set(targets) == {"Mac Beats Mobile", "MacBeatsLiveActivity"}, "Exactly an app and a WidgetKit extension")
    app_id, app = targets["Mac Beats Mobile"]
    widget_id, widget = targets["MacBeatsLiveActivity"]
    expect(app["productType"] == "com.apple.product-type.application", "App product type")
    expect(widget["productType"] == "com.apple.product-type.app-extension", "Widget extension product type")

    # Every graph edge must point to a real object. Keep this explicit so an
    # accidental target/source/configuration omission cannot pass file lint.
    singular_edges = {"fileRef", "productRef", "buildConfigurationList", "productReference", "target", "targetProxy", "containerPortal", "remoteGlobalIDString", "mainGroup", "productRefGroup", "package"}
    plural_edges = {"targets", "buildPhases", "dependencies", "buildConfigurations", "children", "files", "packageReferences", "packageProductDependencies"}
    for key, value in objects.items():
        for field in singular_edges.intersection(value):
            expect(value[field] in objects, f"{key}.{field} resolves")
        for field in plural_edges.intersection(value):
            expect(all(item in objects for item in value[field]), f"{key}.{field} entries resolve")

    def phases(target, kind):
        return [objects[key] for key in target["buildPhases"] if objects[key]["isa"] == kind]

    def source_paths(target):
        sources = phases(target, "PBXSourcesBuildPhase")
        expect(len(sources) == 1, "Exactly one source phase per target")
        result = [objects[objects[key]["fileRef"]]["path"] for key in sources[0]["files"]]
        expect(len(result) == len(set(result)), "No duplicate compile sources")
        for path in result:
            expect((MOBILE / path).is_file(), f"Compile source exists: {path}")
        return set(result)

    app_sources = source_paths(app)
    widget_sources = source_paths(widget)
    expected_widget = {"LiveActivity/MobileActivitySnapshot.swift", "LiveActivity/MacBeatsActivityAttributes.swift",
                       "LiveActivity/MacBeatsLiveActivityWidget.swift", "LiveActivity/MobileActivityViews.swift", "LiveActivity/ToggleLyricModeIntent.swift"}
    expect(widget_sources == expected_widget, "Widget compiles only snapshot, attributes and display views")
    expected_app = {str(path.relative_to(MOBILE)) for folder in ["App", "Shared", "UI"] for path in (MOBILE / folder).glob("*.swift")}
    expected_app |= {"LiveActivity/MobileActivitySnapshot.swift", "LiveActivity/MacBeatsActivityAttributes.swift",
                     "LiveActivity/MobileLiveActivityController.swift", "LiveActivity/MobileActivityViews.swift", "LiveActivity/ToggleLyricModeIntent.swift"}
    expect(app_sources == expected_app, "All app/shared/UI files included; no preview/widget entry point")
    expect("LiveActivity/MacBeatsLiveActivityWidget.swift" not in app_sources, "Widget @main excluded from app")
    expect("App/MacBeatsMobileApp.swift" not in widget_sources, "App @main excluded from widget")
    expect(not any("Preview" in path for path in app_sources | widget_sources), "Mac preview excluded from iOS targets")

    for value in objects.values():
        if value["isa"] == "PBXFileReference" and value.get("sourceTree") == "SOURCE_ROOT":
            expect((MOBILE / value["path"]).exists(), f"File reference exists: {value['path']}")
            expect(not Path(value["path"]).is_absolute() and ".." not in Path(value["path"]).parts, "Portable relative project reference")
        if value["isa"] == "XCBuildConfiguration":
            settings = value["buildSettings"]
            expect(configured or not settings.get("DEVELOPMENT_TEAM"), "No invented signing team in unconfigured export")
            expect("CODE_SIGN_ENTITLEMENTS" not in settings, "No invented MusicKit/private entitlement file")
            expect(settings.get("ENABLE_BITCODE") != "YES", "No obsolete required bitcode")

    def configurations(target):
        return {objects[key]["name"]: objects[key]["buildSettings"]
                for key in objects[target["buildConfigurationList"]]["buildConfigurations"]}

    project_configs = configurations(project)
    expect(set(project_configs) == {"Debug", "Release"}, "Project has both build configurations")
    for settings in project_configs.values():
        expect(settings["IPHONEOS_DEPLOYMENT_TARGET"] == "17.0", "iOS17 deployment floor")
        expect(settings["SDKROOT"] == "iphoneos", "Uses real iOS SDK when available")
    for target, bundle in [(app, "dev.kanhadev.macbeats.mobile"), (widget, "dev.kanhadev.macbeats.mobile.activity")]:
        for mode, settings in configurations(target).items():
            expect(configured or settings["PRODUCT_BUNDLE_IDENTIFIER"] == bundle, f"Correct {mode} default bundle ID")
            expect(settings["CODE_SIGN_STYLE"] == "Automatic", "Signing awaits user's own team")
            expect(settings["TARGETED_DEVICE_FAMILY"] == "1,2", "iPhone and iPad supported")
            expect(settings["SUPPORTED_PLATFORMS"] == "iphoneos iphonesimulator", "Device and simulator destinations declared")
            expect(settings["SWIFT_VERSION"] == "5.0", "UI language mode matches validated preview")
            expect((MOBILE / settings["INFOPLIST_FILE"]).is_file(), "Target Info.plist resolves")
    for settings in configurations(widget).values():
        expect(settings["APPLICATION_EXTENSION_API_ONLY"] == "YES", "Widget extension-safe APIs enabled")
        expect(settings["SKIP_INSTALL"] == "YES", "Widget packaged within containing app")
    for mode, settings in configurations(app).items():
        widget_settings = configurations(widget)[mode]
        expect(widget_settings["PRODUCT_BUNDLE_IDENTIFIER"].startswith(settings["PRODUCT_BUNDLE_IDENTIFIER"] + "."), "Extension bundle is nested under app ID")
        expect(settings.get("ASSETCATALOG_COMPILER_APPICON_NAME") == "AppIcon", "App icon build setting")
        expect(settings.get("DEVELOPMENT_TEAM", "") == widget_settings.get("DEVELOPMENT_TEAM", ""), "App and widget use the same signing team")
        expect("-ObjC" in settings.get("OTHER_LDFLAGS", []), "Official Objective-C Spotify SDK categories linked")

    dependencies = [objects[key] for key in app["dependencies"]]
    expect(len(dependencies) == 1 and dependencies[0]["target"] == widget_id, "App builds extension dependency")
    embed = phases(app, "PBXCopyFilesBuildPhase")
    expect(len(embed) == 1 and embed[0]["dstSubfolderSpec"] == "13", "Extension copied into PlugIns")
    expect(len(embed[0]["files"]) == 1 and objects[embed[0]["files"][0]]["fileRef"] == widget["productReference"], "Embeds correct extension product")
    expect("CodeSignOnCopy" in objects[embed[0]["files"][0]]["settings"]["ATTRIBUTES"], "Embedded extension signing declared")

    packages = [objects[key] for key in project["packageReferences"]]
    expect(len(packages) == 2 and all(package["isa"] == "XCLocalSwiftPackageReference" for package in packages), "Only local shared-core and vendored Spotify packages")
    expect({package["relativePath"] for package in packages} == {"Packages/MacBeatsCore", "Vendor/SpotifyiOS"}, "Packages resolve within portable project root")
    for package in packages:
        expect((MOBILE / package["relativePath"] / "Package.swift").is_file(), "Local package manifest exists")
    products = [objects[key] for key in app["packageProductDependencies"]]
    expect({product["productName"] for product in products} == {"MacBeatsCore", "SpotifyiOS"}, "App links core and official Spotify SDK products")
    linked = [objects[key] for phase in phases(app, "PBXFrameworksBuildPhase") for key in phase["files"]]
    expect(len(linked) == 2 and all(item["productRef"] in app["packageProductDependencies"] for item in linked), "Both package products are linked")
    expect(not widget.get("packageProductDependencies"), "Widget has no catalog/network provider dependency")
    spotify = MOBILE / "Vendor/SpotifyiOS"
    spotify_manifest = (spotify / "Package.swift").read_text()
    expect('.binaryTarget(' in spotify_manifest and 'path: "SpotifyiOS.xcframework"' in spotify_manifest,
           "Spotify SDK resolves to included local binary target")
    expect(".package(" not in spotify_manifest and "https://" not in spotify_manifest,
           "Spotify package needs no build-time package download")
    sdk_info = plistlib.loads((spotify / "SpotifyiOS.xcframework/Info.plist").read_bytes())
    slices = sdk_info["AvailableLibraries"]
    expect(len(slices) == 2, "Spotify includes device and simulator SDK slices")
    expect(any(item.get("SupportedPlatform") == "ios" and item.get("SupportedPlatformVariant") is None
               and "arm64" in item["SupportedArchitectures"] for item in slices), "Spotify arm64 iPhone/iPad slice")
    expect(any(item.get("SupportedPlatformVariant") == "simulator" and "arm64" in item["SupportedArchitectures"]
               for item in slices), "Spotify Apple Silicon simulator slice")
    for item in slices:
        framework = spotify / "SpotifyiOS.xcframework" / item["LibraryIdentifier"] / item["LibraryPath"]
        expect((framework / "Headers/SPTAppRemote.h").is_file(), "Official App Remote public headers included")
        binary = framework / "SpotifyiOS"
        expect(binary.is_file() and binary.stat().st_size > 100_000, "Real Spotify SDK binary included rather than LFS placeholder")
        expect(binary.read_bytes()[:4] in {b"\xca\xfe\xba\xbe", b"\xca\xfe\xba\xbf", b"\xcf\xfa\xed\xfe", b"\xfe\xed\xfa\xcf"},
               "Spotify SDK payload is a Mach-O binary")
    provenance = json.loads((spotify / "UPSTREAM.json").read_text())
    expect(provenance.get("repository") == "https://github.com/spotify/ios-sdk" and provenance.get("tag") == "v5.0.1", "Pinned official Spotify provenance")
    expect((spotify / "Licenses/MPMessagePack-LICENSE.md").is_file(), "Bundled SDK dependency license preserved")

    app_info = plistlib.loads((MOBILE / "Configuration/App-Info.plist").read_bytes())
    widget_info = plistlib.loads((MOBILE / "Configuration/Widget-Info.plist").read_bytes())
    expect(app_info["NSSupportsLiveActivities"] is True, "App declares Live Activities")
    expect(bool(app_info.get("NSAppleMusicUsageDescription")), "Apple Music prompt explains requested use")
    schemes = [scheme for item in app_info["CFBundleURLTypes"] for scheme in item["CFBundleURLSchemes"]]
    expect(schemes == ["macbeats", "macbeats-spotify"], "Independent Live Activity and Spotify callback schemes")
    expect(app_info.get("LSApplicationQueriesSchemes") == ["spotify"], "Spotify app discovery declared")
    expect("UILaunchScreen" in app_info, "Normal launch screen declared")
    expect(app_info.get("UIBackgroundModes") == ["audio"], "Background audio declared only for app-owned Apple Music playback")
    expect("NSSupportsLiveActivitiesFrequentUpdates" not in app_info, "No unfounded frequent-push claim")
    expect(widget_info["NSExtension"]["NSExtensionPointIdentifier"] == "com.apple.widgetkit-extension", "WidgetKit extension declaration")
    expect("NSExtensionPrincipalClass" not in widget_info["NSExtension"], "WidgetBundle uses Swift @main rather than invalid principal class")

    resources = [objects[objects[key]["fileRef"]]["path"] for phase in phases(app, "PBXResourcesBuildPhase") for key in phase["files"]]
    expect(set(resources) == {"Configuration/Assets.xcassets", "Configuration/PrivacyInfo.xcprivacy"}, "App resources include icon and required-reason manifest")
    privacy = plistlib.loads((MOBILE / "Configuration/PrivacyInfo.xcprivacy").read_bytes())
    expect(privacy.get("NSPrivacyTracking") is False, "No tracking declared")
    required_reasons = {item["NSPrivacyAccessedAPIType"]: item["NSPrivacyAccessedAPITypeReasons"] for item in privacy["NSPrivacyAccessedAPITypes"]}
    expect(required_reasons == {"NSPrivacyAccessedAPICategorySystemBootTime": ["35F9.1"], "NSPrivacyAccessedAPICategoryUserDefaults": ["CA92.1"]}, "Local playback clock and own preferences have required API reasons")
    icon_contents = json.loads((MOBILE / "Configuration/Assets.xcassets/AppIcon.appiconset/Contents.json").read_text())
    for item in icon_contents["images"]:
        icon_path = MOBILE / "Configuration/Assets.xcassets/AppIcon.appiconset" / item["filename"]
        expect(icon_path.is_file(), "App icon payload exists")
        icon_data = icon_path.read_bytes()
        expect(icon_data[:8] == b"\x89PNG\r\n\x1a\n" and struct.unpack(">II", icon_data[16:24]) == (1024, 1024), "App icon is native 1024px PNG")
        expect(icon_data[25] == 2, "App icon is opaque RGB without alpha channel")

    manifest = json.loads((MOBILE / "Packages/MacBeatsCore/SourceManifest.json").read_text())
    expect(manifest["schemaVersion"] == 1 and len(manifest["sources"]) == 5, "Generated engine source manifest")
    for item in manifest["sources"]:
        relative = Path(item["generated"])
        expect(relative.parts[0] == "Mobile" and ".." not in relative.parts, "Generated path stays in portable project")
        local = MOBILE.joinpath(*relative.parts[1:])
        expect(local.is_file() and hashlib.sha256(local.read_bytes()).hexdigest() == item["sha256"], f"Core SHA256 verified: {local.name}")
    for package in [MOBILE / "Packages/MacBeatsCore/Package.swift"]:
        expect(".package(" not in package.read_text(), "Core has no remote or desktop package dependency")

    scheme_path = PROJECT / "xcshareddata/xcschemes/Mac Beats Mobile.xcscheme"
    scheme = ET.parse(scheme_path).getroot()
    references = scheme.findall(".//BuildableReference")
    expect(bool(references) and all(ref.attrib["BlueprintIdentifier"] == app_id for ref in references), "Shared scheme references app target")
    expect(all(ref.attrib["ReferencedContainer"] == "container:MacBeatsMobile.xcodeproj" for ref in references), "Shared scheme container resolves")
    expect(scheme.find("BuildAction").attrib["buildImplicitDependencies"] == "YES", "Scheme builds embedded extension dependency")
    expect(scheme.find("ArchiveAction").attrib["buildConfiguration"] == "Release", "Archive uses Release")

    # Validate deterministic generation in a temp folder, without modifying the
    # actual project or trusting a stale handcrafted pbxproj.
    spec = importlib.util.spec_from_file_location("mobile_project_generator", MOBILE / "Configuration/generate-project.py")
    generator = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(generator)
    with tempfile.TemporaryDirectory(prefix="MacBeatsMobileProjectCheck-") as temporary:
        generator.ROOT = Path(temporary)
        generator.PROJECT = generator.ROOT / "MacBeatsMobile.xcodeproj"
        generator.CONFIGURATION = generator.ROOT / "Configuration"
        generator.CONFIGURATION.mkdir()
        with contextlib.redirect_stdout(io.StringIO()):
            generator.generate()
        paths = ["MacBeatsMobile.xcodeproj/xcshareddata/xcschemes/Mac Beats Mobile.xcscheme",
                 "Configuration/App-Info.plist", "Configuration/Widget-Info.plist", "Configuration/PrivacyInfo.xcprivacy"]
        if not configured:
            paths.append("MacBeatsMobile.xcodeproj/project.pbxproj")
        for path in paths:
            expect((MOBILE / path).read_bytes() == (generator.ROOT / path).read_bytes(), f"Generated configuration byte parity: {path}")
    print(f"iOS project: {checks} checks passed (parser, graph, source membership, package, permissions, shared scheme; no iOS compilation)")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--configured", action="store_true", help="Allow your chosen signing team and bundle IDs after configuring Xcode")
    args = parser.parse_args()
    configured = args.configured
    main()
