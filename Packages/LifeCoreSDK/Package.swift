// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "LifeCoreSDK",
    platforms: [.iOS(.v17), .macOS(.v13)],
    products: [.library(name: "LifeCoreSDK", targets: ["LifeCoreSDK"])],
    targets: [
        .binaryTarget(name: "LifeCore", path: "Frameworks/LifeCore.xcframework"),
        .target(name: "LifeCoreSDK", dependencies: ["LifeCore"]),
        .testTarget(
            name: "LifeCoreSDKTests",
            dependencies: ["LifeCoreSDK", "LifeCore"],
            resources: [.copy("Fixtures")]
        ),
    ]
)
