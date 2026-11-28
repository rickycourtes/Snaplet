// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Snaplet",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "Snaplet",
            path: "Sources/Snaplet",
            linkerSettings: [.linkedFramework("Carbon")]
        )
    ]
)
