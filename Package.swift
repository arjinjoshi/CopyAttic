// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "CopyAttic",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "CopyAttic", targets: ["CopyAttic"])],
    targets: [
        .target(name: "CopyAtticCore", linkerSettings: [.linkedLibrary("sqlite3")]),
        .executableTarget(name: "CopyAttic", dependencies: ["CopyAtticCore"]),
        .testTarget(name: "CopyAtticCoreTests", dependencies: ["CopyAtticCore"]),
    ]
)
