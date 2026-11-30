// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Reprise",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(url: "https://github.com/LebJe/TOMLKit.git", from: "0.6.0"),
    ],
    targets: [
        .executableTarget(
            name: "Reprise",
            dependencies: ["TOMLKit"],
            path: "Sources/Reprise"
        ),
    ]
)
