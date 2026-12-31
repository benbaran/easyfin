// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "Cinewisp",
    platforms: [.iOS(.v17), .tvOS(.v17), .macOS(.v13)],
    products: [
        .library(name: "CinewispCore", targets: ["CinewispCore"])
    ],
    targets: [
        .target(name: "CinewispCore", path: "Core"),
        .testTarget(
            name: "CinewispCoreTests",
            dependencies: ["CinewispCore"],
            // The app's own tests share the pretend server.
            path: "Tests",
            exclude: ["App", "Server", "UI"],
            sources: ["Core", "Support"]
        ),
        .testTarget(name: "CinewispServerTests", dependencies: ["CinewispCore"], path: "Tests/Server")
    ]
)
