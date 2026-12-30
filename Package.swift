// swift-tools-version:5.9
import PackageDescription

var targets: [Target] = [
    // Saf hesaplama: platformdan bağımsız, test edilebilir.
    .target(name: "BatteryCore"),
    .testTarget(name: "BatteryCoreTests", dependencies: ["BatteryCore"]),
]
#if os(macOS)
targets.append(.executableTarget(name: "BatteryBar", dependencies: ["BatteryCore"]))
#endif

let package = Package(name: "BatteryBar", platforms: [.macOS(.v13)], targets: targets)
