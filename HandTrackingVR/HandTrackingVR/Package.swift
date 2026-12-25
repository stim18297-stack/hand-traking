// swift-tools-version:5.9
// Only for unit tests of the camera-independent logic: `swift test` on a Mac.
import PackageDescription

let package = Package(
    name: "HandCore",
    platforms: [.macOS(.v13), .iOS(.v16)],
    targets: [
        .target(name: "HandCore", path: "HandTracking/Core"),
        .testTarget(name: "HandCoreTests", dependencies: ["HandCore"], path: "Tests")
    ]
)
