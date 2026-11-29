// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "HomeEnergyBar",
    platforms: [.macOS(.v14)],
    targets: [
        // Home Assistant data rules ported from the Flutter app (no UI).
        .target(name: "HomeEnergyCore"),
        // The menu bar app.
        .executableTarget(name: "HomeEnergyBar", dependencies: ["HomeEnergyCore"]),
        .testTarget(name: "HomeEnergyCoreTests", dependencies: ["HomeEnergyCore"]),
    ]
)
