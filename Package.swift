// swift-tools-version:5.9
import PackageDescription

var targets: [Target] = [
    // Saf hesaplama: platformdan bağımsız, test edilebilir.
    .target(name: "PilCore"),
    .testTarget(name: "PilCoreTests", dependencies: ["PilCore"]),
]
#if os(macOS)
targets.append(.executableTarget(name: "PilBar", dependencies: ["PilCore"]))
#endif

let package = Package(name: "PilBar", platforms: [.macOS(.v13)], targets: targets)
