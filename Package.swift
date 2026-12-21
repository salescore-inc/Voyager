// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "Voyager",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "voyager", targets: ["VoyagerCLI"]),
        .library(name: "VoyagerMuse", targets: ["VoyagerMuse"]),
        .library(name: "VoyagerLink", targets: ["VoyagerLink"]),
        .library(name: "VoyagerActors", targets: ["VoyagerActors"])
    ],
    dependencies: [
        .package(url: "https://github.com/1amageek/swift-actor-system.git", exact: "0.3.0"),
        .package(url: "https://github.com/apple/swift-nio.git", exact: "2.106.1")
    ],
    targets: [
        .executableTarget(name: "VoyagerCLI", dependencies: ["VoyagerLink", "VoyagerMuse", "VoyagerActors", "VoyagerRuntime"]),
        .target(name: "VoyagerRuntime", dependencies: ["VoyagerActors"]),
        .target(name: "VoyagerMuse", dependencies: ["VoyagerLink", "VoyagerRuntime", "VoyagerActors"]),
        .testTarget(name: "VoyagerMuseTests", dependencies: ["VoyagerMuse", "VoyagerRuntime", "VoyagerActors", "VoyagerLink"]),
        .target(name: "VoyagerActors", dependencies: [
            .product(name: "ActorSystemCore", package: "swift-actor-system"),
            .product(name: "ActorSystemDistributed", package: "swift-actor-system")
        ]),
        .target(name: "VoyagerLink", dependencies: [
            "VoyagerActors",
            .product(name: "ActorSystemCore", package: "swift-actor-system"),
            .product(name: "ActorSystemDistributed", package: "swift-actor-system"),
            .product(name: "NIOCore", package: "swift-nio"),
            .product(name: "NIOPosix", package: "swift-nio")
        ]),
        .testTarget(name: "VoyagerLinkTests", dependencies: [
            "VoyagerLink", "VoyagerActors",
            .product(name: "ActorSystemCore", package: "swift-actor-system"),
            .product(name: "NIOCore", package: "swift-nio"),
            .product(name: "NIOPosix", package: "swift-nio")
        ])
    ]
)
