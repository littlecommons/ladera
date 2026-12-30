// swift-tools-version: 6.2
import PackageDescription
let package = Package(name: "Directions", platforms: [.macOS(.v26)],
    targets: [.executableTarget(name: "Directions", swiftSettings: [.defaultIsolation(MainActor.self)])])
