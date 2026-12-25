// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "CleanerCore",
    platforms: [.macOS(.v27)],
    products: [.library(name: "CleanerCore", targets: ["CleanerCore"])],
    targets: [
        .target(name: "CleanerCore", swiftSettings: [.treatAllWarnings(as: .error)]),
        .testTarget(
            name: "CleanerCoreTests",
            dependencies: ["CleanerCore"],
            swiftSettings: [.treatAllWarnings(as: .error)]
        ),
    ]
)
