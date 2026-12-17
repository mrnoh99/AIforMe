// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "AIRouterCore",
    platforms: [.iOS(.v16), .macOS(.v13)],
    products: [
        .library(name: "AIRouterCore", targets: ["AIRouterCore"])
    ],
    targets: [
        .target(name: "AIRouterCore"),
        .testTarget(name: "AIRouterCoreTests", dependencies: ["AIRouterCore"])
    ]
)
