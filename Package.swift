// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "Cinewisp",
    platforms: [.iOS(.v17), .tvOS(.v17), .macOS(.v13)],
    products: [
        .library(name: "CinewispCore", targets: ["CinewispCore"])
    ],
    targets: [
        .target(name: "CinewispCore"),
        .testTarget(name: "CinewispCoreTests", dependencies: ["CinewispCore"])
    ]
)
