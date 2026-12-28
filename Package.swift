// swift-tools-version: 6.2
import PackageDescription

// PhotoMotion — native macOS 14+ dynamic photo display app.
// Layout references Perglasses (perglasses): a single Swift 6 executable
// target, packaged by scripts/build.sh into a signed .app bundle.
let package = Package(
    name: "PhotoMotion",
    defaultLocalization: "zh-Hans",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "PhotoMotion", targets: ["PhotoMotionApp"]),
    ],
    targets: [
        .executableTarget(
            name: "PhotoMotionApp",
            path: "Sources/PhotoMotionApp",
            swiftSettings: [.defaultIsolation(MainActor.self)],
            // FingerprintStore persists dHash/Vision vectors in SQLite.
            linkerSettings: [.linkedLibrary("sqlite3")]
        ),
        .testTarget(
            name: "PhotoMotionTests",
            dependencies: ["PhotoMotionApp"],
            path: "Tests/PhotoMotionTests"
        ),
    ]
)
