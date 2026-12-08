// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Trips",
    platforms: [.macOS(.v15)],
    targets: [
        .executableTarget(
            name: "Trips",
            path: "Sources/Trips"
        ),
        .testTarget(
            name: "TripsTests",
            dependencies: ["Trips"],
            path: "Tests/TripsTests"
        )
    ]
)
