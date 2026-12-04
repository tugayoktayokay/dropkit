// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "DropKit",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(
            name: "DropKitCore",
            targets: ["DropKitCore"]
        ),
        .executable(
            name: "DropKit",
            targets: ["DropKitApp"]
        )
    ],
    targets: [
        .target(
            name: "DropKitCore",
            path: "Sources/DropKitCore"
        ),
        .executableTarget(
            name: "DropKitApp",
            dependencies: ["DropKitCore"],
            path: "Sources/DropKitApp",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("Carbon"),
                .linkedFramework("PDFKit"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("ImageIO"),
                .linkedFramework("UniformTypeIdentifiers"),
                .linkedFramework("ServiceManagement")
            ]
        ),
        .testTarget(
            name: "DropKitCoreTests",
            dependencies: ["DropKitCore"],
            path: "Tests/DropKitCoreTests"
        )
    ]
)
