// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MacBeatsCore",
    platforms: [.iOS(.v17), .macOS(.v15)],
    products: [.library(name: "MacBeatsCore", targets: ["MacBeatsCore"])],
    targets: [.target(name: "MacBeatsCore")]
)
