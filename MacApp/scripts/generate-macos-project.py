#!/usr/bin/env python3
"""Generate a native, self-contained Mac app + Chrome host Xcode project.

The generated targets build Swift directly. No shell build phase, Swift package,
external dependency, desktop checkout or generated CLI binary is needed by Xcode.
Run this intentionally after source membership or the CLI release plist changes.
"""
from pathlib import Path
import hashlib
import plistlib
import shutil
import subprocess
import tempfile
from xml.etree import ElementTree as ET

ROOT = Path(__file__).resolve().parent.parent
PROJECT = ROOT / "MacBeats.xcodeproj"
CONFIGURATION = PROJECT / "Configuration"
CHROME_FILES = ["manifest.json", "content.js", "page-controls.js", "probe.js", "worker.mjs", "protocol.mjs",
                "native-lyrics.js", "web-probe.js", "lyrics-panel.js", "lyrics-protocol.js",
                "popup.html", "popup.js", "popup.css"]
FRAMEWORKS = ["Accelerate", "AppKit", "Carbon", "CoreAudio", "CoreGraphics", "CoreImage",
              "CoreText", "CryptoKit", "Foundation", "IOKit", "ImageIO", "Metal", "MetalKit",
              "NaturalLanguage", "QuartzCore", "SwiftUI", "UniformTypeIdentifiers"]


def identifier(value):
    return hashlib.sha1(("MacBeatsMac:" + value).encode()).hexdigest()[:24].upper()


def quote(value):
    return '"' + str(value).replace("\\", "\\\\").replace('"', '\\"') + '"'


def openstep(value, level=0):
    if isinstance(value, dict):
        return "{\n" + "".join("\t" * (level + 1) + quote(k) + " = " + openstep(v, level + 1) + ";\n" for k, v in value.items()) + "\t" * level + "}"
    if isinstance(value, list):
        return "(\n" + "".join("\t" * (level + 1) + openstep(v, level + 1) + ",\n" for v in value) + "\t" * level + ")"
    return str(value) if isinstance(value, int) else quote(value)


def release_info():
    # Reuse the real CLI bundle metadata; never invent a second release version.
    text = (ROOT / "scripts/build-app.sh").read_text()
    info = plistlib.loads(text.split("<<'PLIST'\n", 1)[1].split("\nPLIST", 1)[0].encode())
    if info["CFBundleIdentifier"] != "local.verciclone.app" or info["CFBundleExecutable"] != "VerciClone":
        raise SystemExit("Unexpected app identity in scripts/build-app.sh")
    return info


def ensure_icon():
    icon = CONFIGURATION / "AppIcon.icns"
    if icon.is_file():
        return
    existing = ROOT / "build/Mac Beats.app/Contents/Resources/AppIcon.icns"
    if existing.is_file():
        shutil.copy2(existing, icon)
        return
    # Only regeneration needs developer tools. The resulting native Xcode
    # project consumes the checked-in icon and runs no script build phase.
    with tempfile.TemporaryDirectory(prefix="macbeats-icon-") as temporary:
        subprocess.run(["swift", str(ROOT / "scripts/make-icon.swift"), temporary], check=True)
        subprocess.run(["iconutil", "-c", "icns", str(Path(temporary) / "Verci.iconset"), "-o", str(icon)], check=True)


def generate():
    subprocess.run(["python3", str(ROOT / "scripts/verify-theme-fonts.py"), str(ROOT / "Resources/ThemeFonts")], check=True)
    CONFIGURATION.mkdir(parents=True, exist_ok=True)
    (PROJECT / "xcshareddata/xcschemes").mkdir(parents=True, exist_ok=True)
    info = release_info()
    ensure_icon()
    app_paths = sorted(str(path.relative_to(ROOT)) for path in (ROOT / "Sources/VerciClone").glob("*.swift"))
    bridge_paths = sorted(str(path.relative_to(ROOT)) for path in (ROOT / "Sources/VerciBridge").glob("*.swift"))
    paints = sorted(str(path.relative_to(ROOT)) for path in (ROOT / "Resources").glob("*Paint.png"))
    if not app_paths or not bridge_paths or not paints:
        raise SystemExit("Required native sources or paint resources are missing.")
    for name in CHROME_FILES:
        if not (ROOT / "Extension" / name).is_file():
            raise SystemExit(f"Required Chrome runtime file missing: {name}")

    objects = {}

    def add(object_name, isa, **values):
        key = identifier(object_name)
        objects[key] = {"isa": isa, **values}
        return key

    source_refs = {path: add("file:" + path, "PBXFileReference", lastKnownFileType="sourcecode.swift",
                            name=Path(path).name, path=path, sourceTree="SOURCE_ROOT") for path in app_paths + bridge_paths}
    resource_paths = paints + ["Resources/KarasunoFlag.png", "Resources/ThemeFonts", "Resources/ThemeMotion", "MacBeats.xcodeproj/Configuration/AppIcon.icns", "MacBeats.xcodeproj/Configuration/PrivacyInfo.xcprivacy"]
    resource_refs = {path: add("file:" + path, "PBXFileReference",
                              lastKnownFileType="folder" if path in {"Resources/ThemeFonts", "Resources/ThemeMotion"} else "image.icns" if path.endswith(".icns") else "text.xml" if path.endswith(".xcprivacy") else "image.png",
                              name=Path(path).name, path=path, sourceTree="SOURCE_ROOT") for path in resource_paths}
    chrome_refs = {name: add("file:Extension/" + name, "PBXFileReference", lastKnownFileType="text.json" if name.endswith(".json") else "text.css" if name.endswith(".css") else "text.html" if name.endswith(".html") else "sourcecode.javascript",
                            name=name, path="Extension/" + name, sourceTree="SOURCE_ROOT") for name in CHROME_FILES}
    info_ref = add("file:info", "PBXFileReference", lastKnownFileType="text.plist.xml", name="Info.plist",
                   path="MacBeats.xcodeproj/Configuration/Info.plist", sourceTree="SOURCE_ROOT")
    app_product = add("product:app", "PBXFileReference", explicitFileType="wrapper.application", includeInIndex=0,
                      path="Mac Beats.app", sourceTree="BUILT_PRODUCTS_DIR")
    host_product = add("product:host", "PBXFileReference", explicitFileType="compiled.mach-o.executable", includeInIndex=0,
                       path="VerciBridge", sourceTree="BUILT_PRODUCTS_DIR")
    framework_refs = {name: add("framework:" + name, "PBXFileReference", lastKnownFileType="wrapper.framework", name=name + ".framework",
                               path="System/Library/Frameworks/" + name + ".framework", sourceTree="SDKROOT") for name in FRAMEWORKS}
    app_sources = add("sources:app", "PBXSourcesBuildPhase", buildActionMask=2147483647,
                      files=[add("build:app:" + path, "PBXBuildFile", fileRef=source_refs[path]) for path in app_paths], runOnlyForDeploymentPostprocessing=0)
    host_sources = add("sources:host", "PBXSourcesBuildPhase", buildActionMask=2147483647,
                       files=[add("build:host:" + path, "PBXBuildFile", fileRef=source_refs[path]) for path in bridge_paths], runOnlyForDeploymentPostprocessing=0)
    app_frameworks = add("frameworks:app", "PBXFrameworksBuildPhase", buildActionMask=2147483647,
                         files=[add("build:framework:" + name, "PBXBuildFile", fileRef=ref) for name, ref in framework_refs.items()], runOnlyForDeploymentPostprocessing=0)
    host_frameworks = add("frameworks:host", "PBXFrameworksBuildPhase", buildActionMask=2147483647, files=[], runOnlyForDeploymentPostprocessing=0)
    resources = add("resources:app", "PBXResourcesBuildPhase", buildActionMask=2147483647,
                    files=[add("build:resource:" + path, "PBXBuildFile", fileRef=ref) for path, ref in resource_refs.items()], runOnlyForDeploymentPostprocessing=0)
    copy_host = add("copy:host", "PBXCopyFilesBuildPhase", buildActionMask=2147483647, dstPath="", dstSubfolderSpec=6,
                    files=[add("build:embedHost", "PBXBuildFile", fileRef=host_product, settings={"ATTRIBUTES": ["CodeSignOnCopy"]})],
                    name="Embed Chrome native host", runOnlyForDeploymentPostprocessing=0)
    copy_chrome = add("copy:chrome", "PBXCopyFilesBuildPhase", buildActionMask=2147483647, dstPath="ChromeExtension", dstSubfolderSpec=7,
                      files=[add("build:chrome:" + name, "PBXBuildFile", fileRef=ref) for name, ref in chrome_refs.items()],
                      name="Bundle Chrome extension", runOnlyForDeploymentPostprocessing=0)
    project_id = identifier("project")
    host_target_id = identifier("target:host")
    host_proxy = add("proxy:host", "PBXContainerItemProxy", containerPortal=project_id, proxyType=1,
                     remoteGlobalIDString=host_target_id, remoteInfo="VerciBridge")
    dependency = add("dependency:host", "PBXTargetDependency", target=host_target_id, targetProxy=host_proxy)
    app_group = add("group:app", "PBXGroup", children=[source_refs[path] for path in app_paths], name="Mac Beats sources", sourceTree="<group>")
    host_group = add("group:host", "PBXGroup", children=[source_refs[path] for path in bridge_paths], name="Chrome native host", sourceTree="<group>")
    resource_group = add("group:resources", "PBXGroup", children=list(resource_refs.values()) + [info_ref], name="Resources and configuration", sourceTree="<group>")
    chrome_group = add("group:chrome", "PBXGroup", children=list(chrome_refs.values()), name="Chrome extension", sourceTree="<group>")
    frameworks_group = add("group:frameworks", "PBXGroup", children=list(framework_refs.values()), name="Apple SDK frameworks", sourceTree="<group>")
    products_group = add("group:products", "PBXGroup", children=[app_product, host_product], name="Products", sourceTree="<group>")
    main_group = add("group:main", "PBXGroup", children=[app_group, host_group, resource_group, chrome_group, frameworks_group, products_group], sourceTree="<group>")
    project_base = {
        "ALWAYS_SEARCH_USER_PATHS": "NO", "CLANG_ENABLE_MODULES": "YES", "CLANG_ENABLE_OBJC_ARC": "YES",
        "ENABLE_USER_SCRIPT_SANDBOXING": "YES", "GCC_C_LANGUAGE_STANDARD": "gnu17",
        "MACOSX_DEPLOYMENT_TARGET": "15.0", "SDKROOT": "macosx", "SUPPORTED_PLATFORMS": "macosx",
        "SWIFT_VERSION": "5.0", "SWIFT_STRICT_CONCURRENCY": "minimal", "ARCHS": "$(ARCHS_STANDARD)",
    }
    # Same local signature policy as the existing CLI build. A recipient can use
    # Sign to Run Locally without an account; Developer ID is a separate choice.
    signing = {"CODE_SIGN_STYLE": "Manual", "CODE_SIGN_IDENTITY": "-", "ENABLE_APP_SANDBOX": "NO", "ENABLE_HARDENED_RUNTIME": "NO"}
    app_base = {**signing, "CURRENT_PROJECT_VERSION": info["CFBundleVersion"], "MARKETING_VERSION": info["CFBundleShortVersionString"],
                "PRODUCT_BUNDLE_IDENTIFIER": info["CFBundleIdentifier"], "PRODUCT_NAME": "Mac Beats", "PRODUCT_MODULE_NAME": "VerciClone",
                "EXECUTABLE_NAME": "VerciClone", "GENERATE_INFOPLIST_FILE": "NO", "INFOPLIST_FILE": "MacBeats.xcodeproj/Configuration/Info.plist",
                "LD_RUNPATH_SEARCH_PATHS": ["$(inherited)", "@executable_path/../Frameworks"], "SKIP_INSTALL": "NO",
                "COMBINE_HIDPI_IMAGES": "YES", "ASSETCATALOG_COMPILER_OPTIMIZATION": "space"}
    host_base = {**signing, "PRODUCT_NAME": "VerciBridge", "PRODUCT_MODULE_NAME": "VerciBridge", "EXECUTABLE_NAME": "VerciBridge",
                 "GENERATE_INFOPLIST_FILE": "NO", "SKIP_INSTALL": "YES"}

    def configurations(name, base):
        ids = []
        for mode in ["Debug", "Release"]:
            settings = dict(base)
            settings.update({"DEBUG_INFORMATION_FORMAT": "dwarf", "ENABLE_TESTABILITY": "YES", "ONLY_ACTIVE_ARCH": "YES",
                             "SWIFT_ACTIVE_COMPILATION_CONDITIONS": ["DEBUG", "$(inherited)"], "SWIFT_OPTIMIZATION_LEVEL": "-Onone"} if mode == "Debug" else
                            {"DEBUG_INFORMATION_FORMAT": "dwarf-with-dsym", "ONLY_ACTIVE_ARCH": "NO", "SWIFT_COMPILATION_MODE": "wholemodule",
                             "SWIFT_OPTIMIZATION_LEVEL": "-O", "VALIDATE_PRODUCT": "YES"})
            ids.append(add("config:" + name + ":" + mode, "XCBuildConfiguration", buildSettings=settings, name=mode))
        return add("configlist:" + name, "XCConfigurationList", buildConfigurations=ids, defaultConfigurationIsVisible=0, defaultConfigurationName="Release")

    app_configs, host_configs, project_configs = configurations("app", app_base), configurations("host", host_base), configurations("project", project_base)
    app_target = add("target:app", "PBXNativeTarget", buildConfigurationList=app_configs,
                     buildPhases=[app_sources, app_frameworks, resources, copy_host, copy_chrome], buildRules=[], dependencies=[dependency],
                     name="Mac Beats", productName="Mac Beats", productReference=app_product, productType="com.apple.product-type.application")
    host_target = add("target:host", "PBXNativeTarget", buildConfigurationList=host_configs,
                      buildPhases=[host_sources, host_frameworks], buildRules=[], dependencies=[], name="VerciBridge", productName="VerciBridge",
                      productReference=host_product, productType="com.apple.product-type.tool")
    add("project", "PBXProject", attributes={"BuildIndependentTargetsInParallel": "YES", "LastSwiftUpdateCheck": "1600", "LastUpgradeCheck": "1600",
        "TargetAttributes": {app_target: {"CreatedOnToolsVersion": "16.0"}, host_target: {"CreatedOnToolsVersion": "16.0"}}},
        buildConfigurationList=project_configs, compatibilityVersion="Xcode 14.0", developmentRegion="en", hasScannedForEncodings=0,
        knownRegions=["en", "Base"], mainGroup=main_group, productRefGroup=products_group,
        projectDirPath="", projectRoot="", targets=[app_target, host_target])
    document = {"archiveVersion": 1, "classes": {}, "objectVersion": 56, "objects": objects, "rootObject": project_id}
    (PROJECT / "project.pbxproj").write_text("// !$*UTF8*$!\n" + openstep(document) + "\n")

    app_info = dict(info)
    app_info.update({"CFBundleDevelopmentRegion": "$(DEVELOPMENT_LANGUAGE)", "CFBundleInfoDictionaryVersion": "6.0",
                     "CFBundleIdentifier": "$(PRODUCT_BUNDLE_IDENTIFIER)", "CFBundleExecutable": "$(EXECUTABLE_NAME)",
                     "CFBundleShortVersionString": "$(MARKETING_VERSION)", "CFBundleVersion": "$(CURRENT_PROJECT_VERSION)"})
    (CONFIGURATION / "Info.plist").write_bytes(plistlib.dumps(app_info, sort_keys=False))
    privacy = {"NSPrivacyTracking": False, "NSPrivacyAccessedAPITypes": [
        {"NSPrivacyAccessedAPIType": "NSPrivacyAccessedAPICategorySystemBootTime", "NSPrivacyAccessedAPITypeReasons": ["35F9.1"]},
        {"NSPrivacyAccessedAPIType": "NSPrivacyAccessedAPICategoryUserDefaults", "NSPrivacyAccessedAPITypeReasons": ["CA92.1"]},
        {"NSPrivacyAccessedAPIType": "NSPrivacyAccessedAPICategoryFileTimestamp", "NSPrivacyAccessedAPITypeReasons": ["C617.1", "3B52.1"]}]}
    (CONFIGURATION / "PrivacyInfo.xcprivacy").write_bytes(plistlib.dumps(privacy, sort_keys=False))

    scheme = ET.Element("Scheme", LastUpgradeVersion="1600", version="1.3")
    build = ET.SubElement(scheme, "BuildAction", parallelizeBuildables="YES", buildImplicitDependencies="YES")
    entries = ET.SubElement(build, "BuildActionEntries")
    entry = ET.SubElement(entries, "BuildActionEntry", buildForTesting="YES", buildForRunning="YES", buildForProfiling="YES", buildForArchiving="YES", buildForAnalyzing="YES")

    def reference(parent):
        ET.SubElement(parent, "BuildableReference", BuildableIdentifier="primary", BlueprintIdentifier=app_target,
                      BuildableName="Mac Beats.app", BlueprintName="Mac Beats", ReferencedContainer="container:MacBeats.xcodeproj")

    reference(entry)
    ET.SubElement(scheme, "TestAction", buildConfiguration="Debug", selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB",
                  selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB", shouldUseLaunchSchemeArgsEnv="YES")
    launch = ET.SubElement(scheme, "LaunchAction", buildConfiguration="Debug", selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB",
                           selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB", launchStyle="0", useCustomWorkingDirectory="NO",
                           ignoresPersistentStateOnLaunch="NO", debugDocumentVersioning="YES", allowLocationSimulation="YES")
    reference(ET.SubElement(launch, "BuildableProductRunnable", runnableDebuggingMode="0"))
    profile = ET.SubElement(scheme, "ProfileAction", buildConfiguration="Release", shouldUseLaunchSchemeArgsEnv="YES", savedToolIdentifier="",
                            useCustomWorkingDirectory="NO", debugDocumentVersioning="YES")
    reference(ET.SubElement(profile, "BuildableProductRunnable", runnableDebuggingMode="0"))
    ET.SubElement(scheme, "AnalyzeAction", buildConfiguration="Debug")
    ET.SubElement(scheme, "ArchiveAction", buildConfiguration="Release", revealArchiveInOrganizer="YES")
    ET.indent(scheme)
    (PROJECT / "xcshareddata/xcschemes/Mac Beats.xcscheme").write_bytes(b'<?xml version="1.0" encoding="UTF-8"?>\n' + ET.tostring(scheme) + b"\n")
    print(f"Generated native Mac app + embedded Chrome host: {len(app_paths)} app sources, {len(bridge_paths)} host sources, {len(paints)} paint assets; {len(objects)} project objects")


if __name__ == "__main__":
    generate()
