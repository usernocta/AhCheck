// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AhCheck",
    platforms: [.macOS(.v13)],
    products: [.executable(name: "AhCheck", targets: ["AhCheck"])],
    targets: [
        .executableTarget(name: "AhCheck"),
        .testTarget(name: "AhCheckTests", dependencies: ["AhCheck"])
    ]
)
