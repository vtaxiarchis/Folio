// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Folio",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Folio", targets: ["Folio"]),
        .library(name: "FolioCore", targets: ["FolioCore"]),
    ],
    targets: [
        .target(
            name: "FolioCore",
            path: "Sources/FolioCore"
        ),
        .executableTarget(
            name: "Folio",
            dependencies: ["FolioCore"],
            path: "Sources/Folio"
        ),
        // Executable checks instead of XCTest/Swift Testing: the Command Line Tools toolchain
        // doesn't include their macro plugins. Run with `swift run FolioCoreTests`.
        .executableTarget(
            name: "FolioCoreTests",
            dependencies: ["FolioCore"],
            path: "Tests/FolioCoreTests"
        ),
    ]
)
