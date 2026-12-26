// swift-tools-version:5.9
import PackageDescription
let package = Package(name: "Cosmorama", platforms: [.macOS(.v14)], targets: [
    .target(name: "CWalk", path: "Sources/CWalk"),
    .executableTarget(name: "Cosmorama", dependencies: ["CWalk"], path: "Sources/Cosmorama", exclude: ["Resources"])])
