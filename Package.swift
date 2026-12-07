// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "Rlogs",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "Rlogs",
            path: "Sources/Rlogs",
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
