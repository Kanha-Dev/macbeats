#!/usr/bin/env python3
"""Generate the two-target iOS project without requiring Xcode or dependencies."""
from pathlib import Path
import hashlib
import plistlib
from xml.etree import ElementTree as ET

ROOT = Path(__file__).resolve().parent.parent
SOURCE_ROOT = ROOT
PROJECT = ROOT / "MacBeatsMobile.xcodeproj"
CONFIGURATION = ROOT / "Configuration"
APP_PATHS = [
    "LiveActivity/MobileActivitySnapshot.swift", "LiveActivity/MacBeatsActivityAttributes.swift", "LiveActivity/MobileLiveActivityController.swift", "LiveActivity/MobileActivityViews.swift", "LiveActivity/ToggleLyricModeIntent.swift",
]
WIDGET_PATHS = [
    "LiveActivity/MobileActivitySnapshot.swift", "LiveActivity/MacBeatsActivityAttributes.swift", "LiveActivity/MacBeatsLiveActivityWidget.swift", "LiveActivity/MobileActivityViews.swift", "LiveActivity/ToggleLyricModeIntent.swift",
]


def identifier(value):
    return hashlib.sha1(("MacBeatsMobile:" + value).encode()).hexdigest()[:24].upper()


def quote(value):
    return '"' + str(value).replace("\\", "\\\\").replace('"', '\\"') + '"'


def openstep(value, level=0):
    if isinstance(value, dict):
        return "{\n" + "".join("\t" * (level + 1) + quote(k) + " = " + openstep(v, level + 1) + ";\n" for k, v in value.items()) + "\t" * level + "}"
    if isinstance(value, list):
        return "(\n" + "".join("\t" * (level + 1) + openstep(v, level + 1) + ",\n" for v in value) + "\t" * level + ")"
    return str(value) if isinstance(value, int) else quote(value)


def generate():
    (PROJECT / "xcshareddata/xcschemes").mkdir(parents=True, exist_ok=True)
    objects = {}

    def add(object_name, isa, **values):
        key = identifier(object_name)
        objects[key] = {"isa": isa, **values}
        return key

    # Discover only the iOS source directories. Mac Preview and tests must never
    # accidentally enter either target. Stable sorting keeps exports reproducible.
    app_paths = sorted(APP_PATHS + [str(path.relative_to(SOURCE_ROOT))
        for folder in ["App", "Shared", "UI"] for path in (SOURCE_ROOT / folder).glob("*.swift")])
    refs = {path: add("file:" + path, "PBXFileReference", lastKnownFileType="sourcecode.swift", name=Path(path).name,
                      path=path, sourceTree="SOURCE_ROOT") for path in sorted(set(app_paths + WIDGET_PATHS))}
    config_refs = []
    for path in ["Configuration/App-Info.plist", "Configuration/Widget-Info.plist", "Configuration/README.md"]:
        config_refs.append(add("file:" + path, "PBXFileReference", lastKnownFileType="text.plist.xml" if path.endswith(".plist") else "net.daringfireball.markdown",
                               name=Path(path).name, path=path, sourceTree="SOURCE_ROOT"))
    app_product = add("product:app", "PBXFileReference", explicitFileType="wrapper.application", includeInIndex=0,
                      path="Mac Beats Mobile.app", sourceTree="BUILT_PRODUCTS_DIR")
    widget_product = add("product:widget", "PBXFileReference", explicitFileType="wrapper.app-extension", includeInIndex=0,
                         path="MacBeatsLiveActivity.appex", sourceTree="BUILT_PRODUCTS_DIR")
    asset_ref = add("file:assets", "PBXFileReference", lastKnownFileType="folder.assetcatalog", path="Configuration/Assets.xcassets", sourceTree="SOURCE_ROOT")
    privacy_ref = add("file:privacy", "PBXFileReference", lastKnownFileType="text.xml", path="Configuration/PrivacyInfo.xcprivacy", sourceTree="SOURCE_ROOT")
    config_refs += [asset_ref, privacy_ref]
    asset_build = add("build:assets", "PBXBuildFile", fileRef=asset_ref)
    privacy_build = add("build:privacy", "PBXBuildFile", fileRef=privacy_ref)
    app_build = [add("build:app:" + path, "PBXBuildFile", fileRef=refs[path]) for path in app_paths]
    widget_build = [add("build:widget:" + path, "PBXBuildFile", fileRef=refs[path]) for path in WIDGET_PATHS]
    package = add("package:core", "XCLocalSwiftPackageReference", relativePath="Packages/MacBeatsCore")
    spotify_package = add("package:spotify", "XCLocalSwiftPackageReference", relativePath="Vendor/SpotifyiOS")
    core = add("product:core", "XCSwiftPackageProductDependency", package=package, productName="MacBeatsCore")
    spotify = add("product:spotify", "XCSwiftPackageProductDependency", package=spotify_package, productName="SpotifyiOS")
    core_build = add("build:core", "PBXBuildFile", productRef=core)
    spotify_build = add("build:spotify", "PBXBuildFile", productRef=spotify)
    embed = add("build:embed", "PBXBuildFile", fileRef=widget_product, settings={"ATTRIBUTES": ["RemoveHeadersOnCopy", "CodeSignOnCopy"]})
    app_sources = add("sources:app", "PBXSourcesBuildPhase", buildActionMask=2147483647, files=app_build, runOnlyForDeploymentPostprocessing=0)
    widget_sources = add("sources:widget", "PBXSourcesBuildPhase", buildActionMask=2147483647, files=widget_build, runOnlyForDeploymentPostprocessing=0)
    app_frameworks = add("frameworks:app", "PBXFrameworksBuildPhase", buildActionMask=2147483647, files=[core_build, spotify_build], runOnlyForDeploymentPostprocessing=0)
    widget_frameworks = add("frameworks:widget", "PBXFrameworksBuildPhase", buildActionMask=2147483647, files=[], runOnlyForDeploymentPostprocessing=0)
    app_resources = add("resources:app", "PBXResourcesBuildPhase", buildActionMask=2147483647, files=[asset_build, privacy_build], runOnlyForDeploymentPostprocessing=0)
    widget_resources = add("resources:widget", "PBXResourcesBuildPhase", buildActionMask=2147483647, files=[], runOnlyForDeploymentPostprocessing=0)
    embed_phase = add("embed:phase", "PBXCopyFilesBuildPhase", buildActionMask=2147483647, dstPath="", dstSubfolderSpec=13,
                      files=[embed], name="Embed App Extensions", runOnlyForDeploymentPostprocessing=0)
    project_id = identifier("project")
    proxy = add("proxy:widget", "PBXContainerItemProxy", containerPortal=project_id, proxyType=1,
                remoteGlobalIDString=identifier("target:widget"), remoteInfo="MacBeatsLiveActivity")
    dependency = add("dependency:widget", "PBXTargetDependency", target=identifier("target:widget"), targetProxy=proxy)
    groups = []
    for folder in ["App", "Shared", "UI", "LiveActivity"]:
        groups.append(add("group:" + folder, "PBXGroup", children=[refs[path] for path in sorted(refs) if path.startswith(folder + "/")], name=folder, sourceTree="<group>"))
    groups.append(add("group:configuration", "PBXGroup", children=config_refs, name="Configuration", sourceTree="<group>"))
    products = add("group:products", "PBXGroup", children=[app_product, widget_product], name="Products", sourceTree="<group>")
    main = add("group:main", "PBXGroup", children=groups + [products], sourceTree="<group>")
    project_base = {
        "ALWAYS_SEARCH_USER_PATHS": "NO", "CLANG_ENABLE_MODULES": "YES", "CLANG_ENABLE_OBJC_ARC": "YES", "CLANG_WARN_DOCUMENTATION_COMMENTS": "YES",
        "ENABLE_USER_SCRIPT_SANDBOXING": "YES", "GCC_C_LANGUAGE_STANDARD": "gnu17", "IPHONEOS_DEPLOYMENT_TARGET": "17.0", "SDKROOT": "iphoneos",
        "SWIFT_VERSION": "6.0", "SWIFT_STRICT_CONCURRENCY": "complete",
    }
    app_base = {
        "ASSETCATALOG_COMPILER_APPICON_NAME": "AppIcon",
        "CODE_SIGN_STYLE": "Automatic", "CURRENT_PROJECT_VERSION": "1", "GENERATE_INFOPLIST_FILE": "NO", "INFOPLIST_FILE": "Configuration/App-Info.plist",
        "LD_RUNPATH_SEARCH_PATHS": ["$(inherited)", "@executable_path/Frameworks"], "MARKETING_VERSION": "0.1.0",
        "PRODUCT_BUNDLE_IDENTIFIER": "dev.kanhadev.macbeats.mobile", "PRODUCT_NAME": "Mac Beats Mobile", "SUPPORTED_PLATFORMS": "iphoneos iphonesimulator",
        "SUPPORTS_MACCATALYST": "NO", "TARGETED_DEVICE_FAMILY": "1,2",
        "SWIFT_VERSION": "5.0",
        "OTHER_LDFLAGS": ["$(inherited)", "-ObjC"],
    }
    widget_base = {
        "APPLICATION_EXTENSION_API_ONLY": "YES", "CODE_SIGN_STYLE": "Automatic", "CURRENT_PROJECT_VERSION": "1", "GENERATE_INFOPLIST_FILE": "NO",
        "INFOPLIST_FILE": "Configuration/Widget-Info.plist", "LD_RUNPATH_SEARCH_PATHS": ["$(inherited)", "@executable_path/Frameworks", "@executable_path/../../Frameworks"],
        "MARKETING_VERSION": "0.1.0", "PRODUCT_BUNDLE_IDENTIFIER": "dev.kanhadev.macbeats.mobile.activity", "PRODUCT_NAME": "MacBeatsLiveActivity", "SKIP_INSTALL": "YES",
        "SUPPORTED_PLATFORMS": "iphoneos iphonesimulator", "SUPPORTS_MACCATALYST": "NO", "TARGETED_DEVICE_FAMILY": "1,2",
        "SWIFT_VERSION": "5.0",
    }

    def configurations(name, base):
        ids = []
        for mode in ["Debug", "Release"]:
            settings = dict(base)
            settings.update({"DEBUG_INFORMATION_FORMAT": "dwarf", "ENABLE_TESTABILITY": "YES", "GCC_OPTIMIZATION_LEVEL": "0", "SWIFT_ACTIVE_COMPILATION_CONDITIONS": ["DEBUG", "$(inherited)"], "SWIFT_OPTIMIZATION_LEVEL": "-Onone"} if mode == "Debug" else
                            {"DEBUG_INFORMATION_FORMAT": "dwarf-with-dsym", "SWIFT_COMPILATION_MODE": "wholemodule", "SWIFT_OPTIMIZATION_LEVEL": "-O", "VALIDATE_PRODUCT": "YES"})
            ids.append(add("config:" + name + ":" + mode, "XCBuildConfiguration", buildSettings=settings, name=mode))
        return add("configlist:" + name, "XCConfigurationList", buildConfigurations=ids, defaultConfigurationIsVisible=0, defaultConfigurationName="Release")

    project_configs = configurations("project", project_base)
    app_configs = configurations("app", app_base)
    widget_configs = configurations("widget", widget_base)
    app_target = add("target:app", "PBXNativeTarget", buildConfigurationList=app_configs, buildPhases=[app_sources, app_frameworks, app_resources, embed_phase], buildRules=[],
                     dependencies=[dependency], name="Mac Beats Mobile", packageProductDependencies=[core, spotify], productName="Mac Beats Mobile", productReference=app_product, productType="com.apple.product-type.application")
    widget_target = add("target:widget", "PBXNativeTarget", buildConfigurationList=widget_configs, buildPhases=[widget_sources, widget_frameworks, widget_resources], buildRules=[],
                        dependencies=[], name="MacBeatsLiveActivity", productName="MacBeatsLiveActivity", productReference=widget_product, productType="com.apple.product-type.app-extension")
    add("project", "PBXProject", attributes={"BuildIndependentTargetsInParallel": "YES", "LastSwiftUpdateCheck": "1600", "LastUpgradeCheck": "1600",
        "TargetAttributes": {app_target: {"CreatedOnToolsVersion": "16.0", "ProvisioningStyle": "Automatic"}, widget_target: {"CreatedOnToolsVersion": "16.0", "ProvisioningStyle": "Automatic"}}},
        buildConfigurationList=project_configs, compatibilityVersion="Xcode 14.0", developmentRegion="en", hasScannedForEncodings=0, knownRegions=["en", "Base"],
        mainGroup=main, packageReferences=[package, spotify_package], productRefGroup=products, projectDirPath="", projectRoot="", targets=[app_target, widget_target])
    contents = {"archiveVersion": 1, "classes": {}, "objectVersion": 56, "objects": objects, "rootObject": project_id}
    (PROJECT / "project.pbxproj").write_text("// !$*UTF8*$!\n" + openstep(contents) + "\n")

    app_info = {
        "CFBundleDevelopmentRegion": "$(DEVELOPMENT_LANGUAGE)", "CFBundleDisplayName": "Mac Beats", "CFBundleExecutable": "$(EXECUTABLE_NAME)",
        "CFBundleIdentifier": "$(PRODUCT_BUNDLE_IDENTIFIER)", "CFBundleInfoDictionaryVersion": "6.0", "CFBundleName": "$(PRODUCT_NAME)", "CFBundlePackageType": "APPL",
        "CFBundleShortVersionString": "$(MARKETING_VERSION)", "CFBundleVersion": "$(CURRENT_PROJECT_VERSION)", "LSRequiresIPhoneOS": True,
        "NSAppleMusicUsageDescription": "Mac Beats reads your Apple Music playback to show matching lyrics and lets you control playback after you choose to connect.",
        "NSSupportsLiveActivities": True,
        "UIBackgroundModes": ["audio"],
        "CFBundleURLTypes": [
            {"CFBundleURLName": "dev.kanhadev.macbeats.mobile.lyrics", "CFBundleURLSchemes": ["macbeats"]},
            {"CFBundleURLName": "dev.kanhadev.macbeats.mobile.spotify", "CFBundleURLSchemes": ["macbeats-spotify"]}],
        "LSApplicationQueriesSchemes": ["spotify"],
        "UILaunchScreen": {}, "UIApplicationSceneManifest": {"UIApplicationSupportsMultipleScenes": False},
        "UISupportedInterfaceOrientations": ["UIInterfaceOrientationPortrait", "UIInterfaceOrientationLandscapeLeft", "UIInterfaceOrientationLandscapeRight"],
        "UISupportedInterfaceOrientations~ipad": ["UIInterfaceOrientationPortrait", "UIInterfaceOrientationPortraitUpsideDown", "UIInterfaceOrientationLandscapeLeft", "UIInterfaceOrientationLandscapeRight"],
    }
    widget_info = {
        "CFBundleDevelopmentRegion": "$(DEVELOPMENT_LANGUAGE)", "CFBundleDisplayName": "Mac Beats Lyrics", "CFBundleExecutable": "$(EXECUTABLE_NAME)",
        "CFBundleIdentifier": "$(PRODUCT_BUNDLE_IDENTIFIER)", "CFBundleInfoDictionaryVersion": "6.0", "CFBundleName": "$(PRODUCT_NAME)", "CFBundlePackageType": "XPC!",
        "CFBundleShortVersionString": "$(MARKETING_VERSION)", "CFBundleVersion": "$(CURRENT_PROJECT_VERSION)", "NSExtension": {"NSExtensionPointIdentifier": "com.apple.widgetkit-extension"},
    }
    for path, value in [(CONFIGURATION / "App-Info.plist", app_info), (CONFIGURATION / "Widget-Info.plist", widget_info)]:
        path.write_bytes(plistlib.dumps(value, sort_keys=False))
    # The lyric clock uses local uptime only to measure elapsed playback time.
    # No boot-time value is transmitted to a service or used for fingerprinting.
    privacy = {"NSPrivacyTracking": False, "NSPrivacyAccessedAPITypes": [
        {"NSPrivacyAccessedAPIType": "NSPrivacyAccessedAPICategorySystemBootTime",
         "NSPrivacyAccessedAPITypeReasons": ["35F9.1"]},
        {"NSPrivacyAccessedAPIType": "NSPrivacyAccessedAPICategoryUserDefaults",
         "NSPrivacyAccessedAPITypeReasons": ["CA92.1"]}]}
    (CONFIGURATION / "PrivacyInfo.xcprivacy").write_bytes(plistlib.dumps(privacy, sort_keys=False))

    scheme = ET.Element("Scheme", LastUpgradeVersion="1600", version="1.3")
    build = ET.SubElement(scheme, "BuildAction", parallelizeBuildables="YES", buildImplicitDependencies="YES")
    entries = ET.SubElement(build, "BuildActionEntries")
    entry = ET.SubElement(entries, "BuildActionEntry", buildForTesting="YES", buildForRunning="YES", buildForProfiling="YES", buildForArchiving="YES", buildForAnalyzing="YES")

    def reference(parent):
        ET.SubElement(parent, "BuildableReference", BuildableIdentifier="primary", BlueprintIdentifier=app_target, BuildableName="Mac Beats Mobile.app",
                      BlueprintName="Mac Beats Mobile", ReferencedContainer="container:MacBeatsMobile.xcodeproj")

    reference(entry)
    ET.SubElement(scheme, "TestAction", buildConfiguration="Debug", selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB",
                  selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB", shouldUseLaunchSchemeArgsEnv="YES")
    launch = ET.SubElement(scheme, "LaunchAction", buildConfiguration="Debug", selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB",
                           selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB", launchStyle="0", useCustomWorkingDirectory="NO", ignoresPersistentStateOnLaunch="NO",
                           debugDocumentVersioning="YES", debugServiceExtension="internal", allowLocationSimulation="YES")
    reference(ET.SubElement(launch, "BuildableProductRunnable", runnableDebuggingMode="0"))
    profile = ET.SubElement(scheme, "ProfileAction", buildConfiguration="Release", shouldUseLaunchSchemeArgsEnv="YES", savedToolIdentifier="",
                            useCustomWorkingDirectory="NO", debugDocumentVersioning="YES")
    reference(ET.SubElement(profile, "BuildableProductRunnable", runnableDebuggingMode="0"))
    ET.SubElement(scheme, "AnalyzeAction", buildConfiguration="Debug")
    ET.SubElement(scheme, "ArchiveAction", buildConfiguration="Release", revealArchiveInOrganizer="YES")
    ET.indent(scheme)
    path = PROJECT / "xcshareddata/xcschemes/Mac Beats Mobile.xcscheme"
    path.write_bytes(b'<?xml version="1.0" encoding="UTF-8"?>\n' + ET.tostring(scheme) + b"\n")
    print(f"Generated iOS app and embedded Live Activity targets: {len(objects)} project objects")


if __name__ == "__main__":
    generate()
