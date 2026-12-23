// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "YanKey",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(name: "YanKey", path: "Sources/YanKey"),
        .testTarget(name: "YanKeyTests", dependencies: ["YanKey"], path: "Tests/YanKeyTests"),
    ]
)
