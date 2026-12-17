// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "Sokiable",
    platforms: [.macOS(.v15)],
    targets: [
        .executableTarget(
            name: "Sokiable",
            path: "Sources/Sokiable",
            linkerSettings: [.linkedLibrary("sqlite3")]
        ),
        .testTarget(name: "SokiableTests", dependencies: ["Sokiable"], path: "Tests/SokiableTests")
    ],
    swiftLanguageModes: [.v5]
)
