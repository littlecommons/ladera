// swift-tools-version: 6.2
import PackageDescription

// Everything that isn't a screen or Bluetooth hardware. It builds and tests on a Mac in seconds.
let package = Package(
    name: "Kit",
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [
        .library(name: "Kit", targets: ["Model", "Devices", "Brewing", "Storage", "Exchange", "Simulation", "Assistant", "Glance"]),
        // All that the lock screen and the widgets need, so they stay small.
        .library(name: "Glance", targets: ["Glance"]),
    ],
    targets: [
        .target(name: "Model"),
        .target(name: "Devices"),
        .target(name: "Brewing", dependencies: ["Model"]),
        .target(name: "Storage", dependencies: ["Model"]),
        .target(name: "Exchange", dependencies: ["Model", "Brewing", "Storage"]),
        .target(name: "Simulation", dependencies: ["Model", "Devices", "Brewing"]),
        .target(name: "Glance", dependencies: ["Model"]),
        .target(name: "Assistant", dependencies: ["Model", "Exchange"]),
        .testTarget(name: "ModelTests", dependencies: ["Model"]),
        .testTarget(name: "DevicesTests", dependencies: ["Devices"]),
        .testTarget(name: "BrewingTests", dependencies: ["Brewing", "Simulation", "Devices"]),
        .testTarget(name: "StorageTests", dependencies: ["Storage", "Model"]),
        .testTarget(name: "GlanceTests", dependencies: ["Glance", "Model"]),
        .testTarget(name: "ExchangeTests", dependencies: ["Exchange", "Simulation", "Assistant"]),
    ]
)
