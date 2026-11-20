// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "EasyFin",
    platforms: [.iOS(.v17), .tvOS(.v17), .macOS(.v13)],
    products: [
        .library(name: "EasyFinCore", targets: ["EasyFinCore"])
    ],
    targets: [
        .target(name: "EasyFinCore"),
        .testTarget(name: "EasyFinCoreTests", dependencies: ["EasyFinCore"])
    ]
)
