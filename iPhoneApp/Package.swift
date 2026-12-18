// swift-tools-version: 6.0
import PackageDescription

// Mac preview only. The iOS app and widget have separate native targets in
// MacBeatsMobile.xcodeproj; this package never claims to build an iOS Simulator.
let package = Package(
    name: "MacBeatsMobilePreview",
    platforms: [.macOS(.v15)],
    products: [.executable(name: "MacBeatsMobilePreview", targets: ["MacBeatsMobilePreview"])],
    dependencies: [.package(path: "Packages/MacBeatsCore")],
    targets: [.executableTarget(
        name: "MacBeatsMobilePreview",
        dependencies: [.product(name: "MacBeatsCore", package: "MacBeatsCore")],
        path: ".",
        exclude: ["Packages", "Configuration", "Tests", "MacBeatsMobile.xcodeproj", "README.md", "TRANSFER-AND-TEST.md", "Tools", "Vendor",
                  "LiveActivity/MacBeatsLiveActivityWidget.swift"],
        sources: ["App", "Shared", "UI", "Preview", "LiveActivity/MobileActivitySnapshot.swift",
                  "LiveActivity/MacBeatsActivityAttributes.swift", "LiveActivity/MobileLiveActivityController.swift",
                  "LiveActivity/MobileActivityViews.swift", "LiveActivity/ToggleLyricModeIntent.swift"]
    )],
    swiftLanguageModes: [.v5]
)
