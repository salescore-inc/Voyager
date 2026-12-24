// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "Voyager",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "voyager", targets: ["VoyagerCLI"]),
        .library(name: "VoyagerLFM", targets: ["VoyagerLFM"]),
        .library(name: "VoyagerMuse", targets: ["VoyagerMuse"]),
        .library(name: "VoyagerLink", targets: ["VoyagerLink"]),
        .library(name: "VoyagerActors", targets: ["VoyagerActors"])
    ],
    dependencies: [
        .package(url: "https://github.com/tayloraswift/jpeg.git", exact: "2.1.0"),
        .package(url: "https://github.com/1amageek/swift-actor-system.git", exact: "0.3.0"),
        .package(url: "https://github.com/apple/swift-nio.git", exact: "2.106.1")
    ],
    targets: [
        .executableTarget(name: "VoyagerCLI", dependencies: ["VoyagerLink", "VoyagerMuse", "VoyagerLFM", "VoyagerActors", "VoyagerRuntime"]),
        .target(name: "VoyagerRuntime", dependencies: ["VoyagerActors", .product(name: "JPEG", package: "jpeg")]),
        .target(name: "VoyagerLFM", dependencies: ["VoyagerLink", "VoyagerRuntime", "VoyagerActors"]),
        .testTarget(name: "VoyagerRuntimeTests", dependencies: ["VoyagerRuntime", "VoyagerActors"]),
        .testTarget(name: "VoyagerLFMTests", dependencies: ["VoyagerLFM", "VoyagerLink", "VoyagerActors", "VoyagerRuntime"]),
        .target(name: "VoyagerMuse", dependencies: ["VoyagerLink", "VoyagerRuntime", "VoyagerActors"]),
        .testTarget(name: "VoyagerMuseTests", dependencies: ["VoyagerMuse", "VoyagerRuntime", "VoyagerActors", "VoyagerLink"]),
        .testTarget(name: "VoyagerVisionTests", dependencies: ["VoyagerLFM", "VoyagerMuse", "VoyagerLink", "VoyagerActors"]),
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
