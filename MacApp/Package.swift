// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MacBeats",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "VerciClone", targets: ["VerciClone"]),
        .executable(name: "VerciBridge", targets: ["VerciBridge"]),
    ],
    targets: [
        .executableTarget(name: "VerciClone", swiftSettings: [.swiftLanguageMode(.v5)]),
        .executableTarget(name: "VerciBridge", swiftSettings: [.swiftLanguageMode(.v5)]),
    ]
)
